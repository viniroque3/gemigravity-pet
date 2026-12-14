#!/usr/bin/env python3
"""Shared HTTP client, risk classifier, and unified today-topics store for GemiGravity Pet hooks."""

import datetime
import json
import os
import pathlib
import urllib.request

PET_URL = "http://127.0.0.1:23334/state"
PET_PERM_URL = "http://127.0.0.1:23334/permission"
TOPICS_FILE = pathlib.Path.home() / ".gemini" / "config" / "gemigravity_recent_topics.json"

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


def post_state(state: str, label: str = "", provider: str = "") -> None:
    payload = {"state": state, "label": label}
    if provider:
        payload["provider"] = provider
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        PET_URL,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=0.18):
            pass
    except Exception:
        pass


def request_pet_permission(tool: str, detail: str, provider: str = "") -> str:
    payload = {"tool": tool, "detail": detail}
    if provider:
        payload["provider"] = provider
    data = json.dumps(payload).encode("utf-8")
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


def is_risky_command(cmd: str) -> bool:
    low = (cmd or "").lower()
    if any(pat in low for pat in RISKY_PATTERNS):
        return True
    if "rm -rf " in low and "/applications/gemigravitypet.app" not in low and "iconset" not in low:
        return True
    return False


def describe_command_action(cmd: str, summary: str = "") -> str:
    actions = []
    low = (cmd or "").lower()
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
        return "Will " + ", ".join(actions[:-1]) + (" and " + actions[-1] if len(actions) > 1 else actions[0]) + "."
    if summary:
        return f"Run: {summary}"
    first_line = cmd.splitlines()[0] if cmd else "terminal command"
    return f"Run in terminal: {first_line[:90]}"


def summarize_task(raw: str, max_len: int = 46) -> str:
    cleaned = " ".join((raw or "").split())
    if not cleaned:
        return ""
    if len(cleaned) <= max_len:
        return cleaned
    cut = cleaned[:max_len].rsplit(" ", 1)[0]
    return (cut if len(cut) >= 16 else cleaned[:max_len]) + "…"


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


def load_today_topics() -> list[dict]:
    today_iso = datetime.datetime.now().astimezone().date().isoformat()
    if not TOPICS_FILE.exists():
        return []
    try:
        raw = json.loads(TOPICS_FILE.read_text(encoding="utf-8"))
        return [t for t in raw if isinstance(t, dict) and t.get("date") == today_iso]
    except Exception:
        return []


def save_topics(topics: list[dict]) -> None:
    try:
        TOPICS_FILE.parent.mkdir(parents=True, exist_ok=True)
        TOPICS_FILE.write_text(json.dumps(topics, ensure_ascii=False, indent=2), encoding="utf-8")
    except Exception:
        pass


def upsert_topic(
    topic_id: str,
    title: str,
    provider: str,
    cwd: str = "",
    project_id: str = "",
    status: str = "working",
    status_label: str = "",
) -> str:
    if not topic_id:
        return summarize_task(title)
    today_iso = datetime.datetime.now().astimezone().date().isoformat()
    existing = load_today_topics()
    prev = next((t for t in existing if t.get("id") == topic_id), {})
    final_title = (title or prev.get("title") or (pathlib.Path(cwd).name if cwd else topic_id[:8])).strip()[:64]
    final_cwd = cwd or prev.get("cwd", "")
    final_lbl = status_label or ("Working" if status == "working" else status.capitalize())
    entry = {
        "id": topic_id,
        "title": final_title,
        "provider": provider,
        "projectId": project_id or prev.get("projectId", ""),
        "cwd": final_cwd,
        "running": status in ("thinking", "working", "planning", "swarm", "searching", "approval"),
        "status": status,
        "statusLabel": final_lbl,
        "date": today_iso,
    }
    others = [t for t in existing if t.get("id") != topic_id]
    save_topics([entry] + others)
    return final_title
