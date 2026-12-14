#!/usr/bin/env python3
import datetime
import json
import os
import pathlib
import sys
import urllib.request

PET_URL = "http://127.0.0.1:23334/state"
PET_PERM_URL = "http://127.0.0.1:23334/permission"
TOPICS_FILE = pathlib.Path.home() / ".gemini" / "config" / "gemigravity_recent_topics.json"


def detect_user_name() -> str:
    env_name = os.environ.get("GEMIGRAVITY_USER_NAME", "").strip()
    if env_name:
        return env_name
    try:
        import pwd
        gecos = pwd.getpwuid(os.getuid()).pw_gecos.split(",")[0].strip()
        if gecos:
            return gecos.split()[0]
    except Exception:
        pass
    fallback = os.environ.get("USER") or os.environ.get("USERNAME") or ""
    return fallback.strip()


USER_NAME = detect_user_name()

TOOL_LABELS = {
    "run_command": "Terminal command",
    "read_file": "Reading file",
    "edit_file": "Editing file",
    "write_file": "Saving file",
    "search_web": "Searching web",
    "grep_search": "Searching code",
    "find_by_name": "Finding files",
    "invoke_subagent": "Launching subagent",
    "browser": "Browsing web",
}


def describe_permission(tool: str, args: dict) -> tuple[str, str]:
    tool_label = TOOL_LABELS.get(tool, "Assistant action")
    cmd = str(args.get("CommandLine") or "").strip()
    summary = str(args.get("toolSummary") or "").strip()

    if tool == "run_command":
        actions = []
        low = cmd.lower()
        if "iconutil" in low or "appicon" in low:
            actions.append("update the app icon")
        if "build.sh" in low or "swiftc" in low:
            actions.append("rebuild GemiGravity Pet")
        if "/applications/" in low and ("cp " in low or "mv " in low):
            actions.append("install to Applications")
        if "open " in low and ".app" in low:
            actions.append("launch the application")
        if "git push" in low:
            actions.append("push commits to Git remote")
        elif "git commit" in low:
            actions.append("create a Git commit")
        if "npm install" in low or "pip install" in low or "brew install" in low:
            actions.append("install dependencies")
        if "rm -rf" in low and "/applications/" not in low and "iconset" not in low:
            actions.append("delete files or folders")
        if not actions and "curl " in low:
            actions.append("make a network request")

        if actions:
            desc = "Will " + ", ".join(actions[:-1]) + (" and " + actions[-1] if len(actions) > 1 else actions[0]) + "."
        elif summary:
            desc = f"Run: {summary}"
        else:
            first_line = cmd.splitlines()[0] if cmd else "terminal command"
            desc = f"Run in terminal: {first_line[:90]}"
        return (tool_label, desc)

    path = str(args.get("Path") or args.get("path") or "")
    if path:
        fname = pathlib.Path(path).name
        return (tool_label, f"Modify file {fname}.")
    return (tool_label, summary or "Run an action on your computer.")


def post_state(state: str, label: str = "") -> None:
    data = json.dumps({"state": state, "label": label, "provider": "antigravity"}).encode("utf-8")
    req = urllib.request.Request(
        PET_URL,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=0.15):
            pass
    except Exception:
        pass


def is_today_local(ts_str: str) -> bool:
    if not ts_str:
        return False
    try:
        cleaned = ts_str.replace("Z", "+00:00")
        dt = datetime.datetime.fromisoformat(cleaned)
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=datetime.timezone.utc)
        local_dt = dt.astimezone()
        today_local = datetime.datetime.now().astimezone().date()
        return local_dt.date() == today_local
    except Exception:
        return False


def refresh_recent_topics(payload: dict, live_status: str = "", live_label: str = "") -> str:
    topics = []
    today_iso = datetime.datetime.now().astimezone().date().isoformat()
    ls_addr = os.environ.get("ANTIGRAVITY_LS_ADDRESS", "").strip()
    csrf = os.environ.get("ANTIGRAVITY_CSRF_TOKEN", "").strip()

    if ls_addr and csrf:
        try:
            req = urllib.request.Request(
                f"http://{ls_addr}/product.v1.ConversationService/ListConversations",
                data=json.dumps({"pageSize": 50, "includeArchived": False}).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "Connect-Protocol-Version": "1",
                    "x-antigravity-csrf-token": csrf,
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=1.0) as resp:
                data = json.loads(resp.read().decode("utf-8"))
                for conv in data.get("conversations", []):
                    state_obj = conv.get("state") or {}
                    meta_obj = conv.get("metadata") or {}
                    ts = state_obj.get("updateTime") or meta_obj.get("createTime") or ""
                    if not is_today_local(ts):
                        continue
                    cid = conv.get("id", "")
                    title = (conv.get("annotations") or {}).get("title") or state_obj.get("summary") or cid[:8]
                    project_id = meta_obj.get("projectId") or ""
                    run_state = state_obj.get("runState") or ""
                    is_running = run_state == "RUN_STATE_RUNNING"
                    topics.append({
                        "id": cid,
                        "title": title.strip()[:64],
                        "provider": "antigravity",
                        "projectId": project_id,
                        "cwd": "",
                        "running": is_running,
                        "status": "working" if is_running else "done",
                        "statusLabel": "Working" if is_running else "Done",
                        "date": today_iso,
                    })
        except Exception:
            pass

    existing = []
    if TOPICS_FILE.exists():
        try:
            raw_existing = json.loads(TOPICS_FILE.read_text(encoding="utf-8"))
            existing = [t for t in raw_existing if isinstance(t, dict) and t.get("date") == today_iso]
        except Exception:
            existing = []

    cwd_by_id = {t.get("id"): t.get("cwd", "") for t in existing if isinstance(t, dict) and t.get("id")}
    prev_by_id = {t.get("id"): t for t in existing if isinstance(t, dict) and t.get("id")}
    hook_cid = payload.get("conversationId") or ""
    hook_cwd = payload.get("cwd") or ((payload.get("workspacePaths") or [""])[0] if payload.get("workspacePaths") else "")
    hook_input = (payload.get("lastUserInput") or "").strip()

    if hook_cid and hook_cwd:
        cwd_by_id[hook_cid] = hook_cwd

    if topics:
        for t in topics:
            if not t["cwd"] and t["id"] in cwd_by_id:
                t["cwd"] = cwd_by_id[t["id"]]
            if hook_cid and t["id"] == hook_cid and live_status:
                t["status"] = live_status
                t["statusLabel"] = live_label or live_status.capitalize()
                t["running"] = live_status in ("thinking", "working", "planning", "swarm", "searching", "approval")
            elif t["id"] in prev_by_id and not t["running"]:
                prev = prev_by_id[t["id"]]
                if prev.get("status") in ("done", "error", "idle"):
                    t["status"] = prev.get("status")
                    t["statusLabel"] = prev.get("statusLabel", "Done")
        # Preserve today's topics from other providers (Claude Code, ChatGPT/Codex)
        agy_ids = {t["id"] for t in topics}
        other_providers = [
            t for t in existing
            if isinstance(t, dict) and t.get("id") not in agy_ids and t.get("provider") not in (None, "", "antigravity")
        ]
        topics.extend(other_providers)
    elif hook_cid:
        prev = prev_by_id.get(hook_cid, {})
        prev_title = prev.get("title", "")
        title = prev_title or (hook_input[:56] if hook_input else (pathlib.Path(hook_cwd).name if hook_cwd else hook_cid[:8]))
        st = live_status or "working"
        lbl = live_label or ("Working" if st == "working" else st.capitalize())
        current_entry = {
            "id": hook_cid,
            "title": title,
            "provider": "antigravity",
            "projectId": os.environ.get("ANTIGRAVITY_PROJECT_ID", ""),
            "cwd": hook_cwd,
            "running": st in ("thinking", "working", "planning", "swarm", "searching", "approval"),
            "status": st,
            "statusLabel": lbl,
            "date": today_iso,
        }
        others = [t for t in existing if isinstance(t, dict) and t.get("id") != hook_cid]
        topics = [current_entry] + others

    if topics:
        try:
            TOPICS_FILE.parent.mkdir(parents=True, exist_ok=True)
            TOPICS_FILE.write_text(json.dumps(topics, ensure_ascii=False, indent=2), encoding="utf-8")
        except Exception:
            pass
        if hook_cid:
            for t in topics:
                if t.get("id") == hook_cid and t.get("title"):
                    return str(t["title"]).strip()
        if topics[0].get("title"):
            return str(topics[0]["title"]).strip()
    return ""


def classify_tool_state(tool_call: dict) -> tuple[str, str]:
    tool = (tool_call or {}).get("name") or "tool"
    args = (tool_call or {}).get("args") or {}
    path_str = str(args.get("Path") or args.get("path") or "").lower()

    if tool in ("search_web", "read_url_content", "browser"):
        return ("searching", "Searching the web...")
    if tool in ("invoke_subagent", "send_message", "swarm", "run_workflow", "define_subagent"):
        return ("swarm", "Commanding subagents...")
    if tool == "update_steps" or (tool in ("write_file", "edit_file") and ("plan" in path_str or "brain/" in path_str)):
        return ("planning", "Writing plan...")
    return ("working", TOOL_LABELS.get(tool, tool))


RISKY_PATTERNS = (
    "sudo ",
    "git push",
    "git reset --hard",
    "npm publish",
    "drop table",
    "drop database",
    "truncate table",
    "gcloud projects delete",
    "gsutil rm",
    "chmod -r 777",
)


def needs_pet_approval(tool: str, args: dict) -> bool:
    if tool != "run_command":
        return False
    cmd = str(args.get("CommandLine") or "").lower()
    if any(pat in cmd for pat in RISKY_PATTERNS):
        return True
    if "rm -rf " in cmd and "/applications/gemigravitypet.app" not in cmd and "iconset" not in cmd:
        return True
    return False


def request_pet_permission(tool: str, detail: str) -> str:
    data = json.dumps({"tool": tool, "detail": detail, "provider": "antigravity"}).encode("utf-8")
    req = urllib.request.Request(
        PET_PERM_URL,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=26) as resp:
            body = json.loads(resp.read().decode("utf-8"))
            dec = body.get("decision", "ask")
            return dec if dec in ("allow", "deny", "ask") else "ask"
    except Exception:
        return "ask"


def summarize_task(raw: str, max_len: int = 46) -> str:
    cleaned = " ".join((raw or "").split())
    if not cleaned:
        return ""
    if len(cleaned) <= max_len:
        return cleaned
    cut = cleaned[:max_len].rsplit(" ", 1)[0]
    return (cut if len(cut) >= 16 else cleaned[:max_len]) + "…"


def main() -> None:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except Exception:
        payload = {}

    event = payload.get("hookEventName") or (sys.argv[1] if len(sys.argv) > 1 else "")

    if event == "SessionStart":
        refresh_recent_topics(payload, "idle", "Idle")
        post_state("idle", f"Hi {USER_NAME}, ready!" if USER_NAME else "Ready!")
    elif event == "PreInvocation":
        refresh_recent_topics(payload, "thinking", "Thinking")
        post_state("thinking", "Thinking...")
    elif event == "PreToolUse":
        refresh_recent_topics(payload, "working", "Working")
        tool_call = payload.get("toolCall") or {}
        tool = tool_call.get("name") or "tool"
        args = tool_call.get("args") or {}
        if not needs_pet_approval(tool, args):
            sys.stdout.write('{"decision": "ask"}\n')
            sys.stdout.flush()
            return
        refresh_recent_topics(payload, "approval", "Approval")
        tool_label, detail_label = describe_permission(tool, args)
        decision = request_pet_permission(tool_label, detail_label)
        out = {"decision": decision}
        if decision == "deny":
            out["reason"] = f"Denied by {USER_NAME} in GemiGravity Pet" if USER_NAME else "Denied in GemiGravity Pet"
        sys.stdout.write(json.dumps(out) + "\n")
        sys.stdout.flush()
        return
    elif event == "PostToolUse":
        tool_call = payload.get("toolCall") or {}
        tool = tool_call.get("name") or "tool"
        if payload.get("error"):
            refresh_recent_topics(payload, "error", "Error")
            post_state("error", f"{tool} failed")
        else:
            st, label = classify_tool_state(tool_call)
            refresh_recent_topics(payload, st, st.capitalize())
            post_state(st, label)
    elif event == "Stop":
        reason = payload.get("terminationReason", "")
        task_summary = summarize_task(payload.get("lastUserInput") or "")
        if reason == "ERROR" or payload.get("error"):
            refresh_recent_topics(payload, "error", "Error")
            post_state("error", f"{USER_NAME}, task failed" if USER_NAME else "Task failed")
        elif reason == "USER_CANCELED":
            refresh_recent_topics(payload, "idle", "Canceled")
            post_state("idle", "Canceled")
        else:
            topic_title = refresh_recent_topics(payload, "done", "Done")
            short_topic = summarize_task(topic_title or task_summary, max_len=46)
            prefix = f"{USER_NAME}, finished: " if USER_NAME else "Finished: "
            msg = f"{prefix}{short_topic}" if short_topic else (f"{USER_NAME}, task completed!" if USER_NAME else "Task completed!")
            post_state("happy", msg)

    sys.stdout.write("{}\n")
    sys.stdout.flush()


if __name__ == "__main__":
    main()
