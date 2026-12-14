#!/usr/bin/env python3
"""OpenAI Codex CLI notify hook adapter for GemiGravity Pet (~/.codex/config.toml)."""

import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from pet_client import USER_NAME, post_state, summarize_task, upsert_topic

PROVIDER = "chatgpt"


def main() -> None:
    payload = {}
    if len(sys.argv) > 1:
        try:
            payload = json.loads(sys.argv[1])
        except Exception:
            payload = {}
    if not payload:
        try:
            raw = sys.stdin.read()
            payload = json.loads(raw) if raw.strip() else {}
        except Exception:
            payload = {}

    event_type = str(payload.get("type") or "agent-turn-complete")
    thread_id = str(payload.get("thread-id") or payload.get("thread_id") or payload.get("session_id") or "")
    cwd = str(payload.get("cwd") or "")
    input_msgs = payload.get("input-messages") or payload.get("input_messages") or []
    last_user = ""
    if isinstance(input_msgs, list) and input_msgs:
        last_item = input_msgs[-1]
        if isinstance(last_item, str):
            last_user = last_item
        elif isinstance(last_item, dict):
            last_user = str(last_item.get("content") or last_item.get("text") or "")
    last_assistant = str(payload.get("last-assistant-message") or payload.get("last_assistant_message") or "")

    title = summarize_task(last_user or last_assistant or (pathlib.Path(cwd).name if cwd else "ChatGPT Codex"), max_len=56)

    if "error" in event_type.lower() or payload.get("error"):
        if thread_id:
            upsert_topic(thread_id, title, PROVIDER, cwd=cwd, status="error", status_label="Error")
        post_state("error", f"{USER_NAME}, Codex error" if USER_NAME else "Codex error", provider=PROVIDER)
    else:
        saved_title = upsert_topic(thread_id, title, PROVIDER, cwd=cwd, status="done", status_label="Done") if thread_id else title
        short_topic = summarize_task(saved_title, max_len=46)
        prefix = f"{USER_NAME}, finished: " if USER_NAME else "Finished: "
        msg = f"{prefix}{short_topic}" if short_topic else (f"{USER_NAME}, ChatGPT finished!" if USER_NAME else "ChatGPT finished!")
        post_state("happy", msg, provider=PROVIDER)


if __name__ == "__main__":
    main()
