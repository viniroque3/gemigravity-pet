#!/usr/bin/env python3
"""Claude Code lifecycle hook adapter for GemiGravity Pet (~/.claude/settings.json)."""

import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from pet_client import (
    USER_NAME,
    describe_command_action,
    is_risky_command,
    post_state,
    request_pet_permission,
    summarize_task,
    upsert_topic,
)

PROVIDER = "claude"

TOOL_LABELS = {
    "Bash": "Terminal command",
    "Read": "Reading file",
    "Edit": "Editing file",
    "MultiEdit": "Editing files",
    "Write": "Saving file",
    "Glob": "Finding files",
    "Grep": "Searching code",
    "WebSearch": "Searching web",
    "WebFetch": "Reading web page",
    "Task": "Launching subagent",
    "Agent": "Launching subagent",
    "EnterPlanMode": "Writing plan...",
    "TodoWrite": "Planning tasks...",
}


def classify_claude_tool(tool_name: str, tool_input: dict) -> tuple[str, str]:
    low = (tool_name or "").lower()
    path_str = str((tool_input or {}).get("file_path") or (tool_input or {}).get("path") or "").lower()
    if low in ("websearch", "webfetch") or "search" in low and "web" in low:
        return ("searching", "Searching the web...")
    if low in ("task", "agent") or "subagent" in low:
        return ("swarm", "Commanding subagents...")
    if low in ("enterplanmode", "todowrite") or ("plan" in path_str and low in ("write", "edit")):
        return ("planning", "Writing plan...")
    return ("working", TOOL_LABELS.get(tool_name, tool_name or "Working..."))


def main() -> None:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
    except Exception:
        payload = {}

    event = payload.get("hook_event_name") or (sys.argv[1] if len(sys.argv) > 1 else "")
    session_id = str(payload.get("session_id") or "")
    cwd = str(payload.get("cwd") or "")
    prompt_text = str(payload.get("prompt") or "")

    if event == "SessionStart":
        if session_id:
            upsert_topic(session_id, pathlib.Path(cwd).name if cwd else "Claude session", PROVIDER, cwd=cwd, status="idle", status_label="Idle")
        post_state("idle", f"Hi {USER_NAME}, Claude ready!" if USER_NAME else "Claude ready!", provider=PROVIDER)

    elif event == "UserPromptSubmit":
        title = summarize_task(prompt_text, max_len=56)
        if session_id:
            upsert_topic(session_id, title, PROVIDER, cwd=cwd, status="thinking", status_label="Thinking")
        post_state("thinking", "Claude thinking...", provider=PROVIDER)

    elif event == "PreToolUse":
        tool_name = str(payload.get("tool_name") or "")
        tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
        st, label = classify_claude_tool(tool_name, tool_input)
        if session_id:
            upsert_topic(session_id, "", PROVIDER, cwd=cwd, status=st, status_label=st.capitalize())

        if tool_name == "Bash":
            cmd = str(tool_input.get("command") or "")
            if is_risky_command(cmd):
                if session_id:
                    upsert_topic(session_id, "", PROVIDER, cwd=cwd, status="approval", status_label="Approval")
                desc = describe_command_action(cmd, str(tool_input.get("description") or ""))
                decision = request_pet_permission("Claude Bash", desc, provider=PROVIDER)
                out = {
                    "hookSpecificOutput": {
                        "hookEventName": "PreToolUse",
                        "permissionDecision": decision,
                        "permissionDecisionReason": (
                            f"Denied by {USER_NAME} in GemiGravity Pet" if decision == "deny" else "Reviewed in GemiGravity Pet"
                        ),
                    }
                }
                sys.stdout.write(json.dumps(out) + "\n")
                sys.stdout.flush()
                return

        post_state(st, label, provider=PROVIDER)

    elif event == "PostToolUse":
        tool_name = str(payload.get("tool_name") or "tool")
        tool_input = payload.get("tool_input") if isinstance(payload.get("tool_input"), dict) else {}
        tool_resp = payload.get("tool_response")
        is_err = False
        if isinstance(tool_resp, dict) and (tool_resp.get("is_error") or tool_resp.get("error")):
            is_err = True
        if is_err:
            if session_id:
                upsert_topic(session_id, "", PROVIDER, cwd=cwd, status="error", status_label="Error")
            post_state("error", f"{tool_name} failed", provider=PROVIDER)
        else:
            st, label = classify_claude_tool(tool_name, tool_input)
            post_state(st, label, provider=PROVIDER)

    elif event == "Notification":
        msg = summarize_task(str(payload.get("message") or "Needs your input"), max_len=46)
        if session_id:
            upsert_topic(session_id, "", PROVIDER, cwd=cwd, status="approval", status_label="Waiting")
        post_state("approval", f"{USER_NAME}, {msg}" if USER_NAME else msg, provider=PROVIDER)

    elif event == "Stop":
        title = upsert_topic(session_id, "", PROVIDER, cwd=cwd, status="done", status_label="Done") if session_id else ""
        short_topic = summarize_task(title, max_len=46)
        prefix = f"{USER_NAME}, finished: " if USER_NAME else "Finished: "
        msg = f"{prefix}{short_topic}" if short_topic else (f"{USER_NAME}, Claude finished!" if USER_NAME else "Claude finished!")
        post_state("happy", msg, provider=PROVIDER)

    sys.stdout.write("{}\n")
    sys.stdout.flush()


if __name__ == "__main__":
    main()
