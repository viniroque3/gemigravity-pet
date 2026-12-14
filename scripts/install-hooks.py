#!/usr/bin/env python3
"""Safely register GemiGravity Pet hooks for Antigravity, Claude Code, and OpenAI Codex CLI."""

import argparse
import json
import pathlib
import re
import sys


def install_antigravity(repo_root: pathlib.Path, py: str) -> None:
    hook_script = repo_root / "hook" / "agy-pet-hook.py"
    hooks_path = pathlib.Path.home() / ".gemini" / "config" / "hooks.json"
    hooks_path.parent.mkdir(parents=True, exist_ok=True)
    cmd_base = f'"{py}" "{hook_script}"'

    data = json.loads(hooks_path.read_text(encoding="utf-8")) if hooks_path.exists() else {}
    data["gemigravity-pet"] = {
        "SessionStart": [{"type": "command", "command": f"{cmd_base} SessionStart", "timeout": 2}],
        "PreInvocation": [{"type": "command", "command": f"{cmd_base} PreInvocation", "timeout": 2}],
        "PreToolUse": [
            {
                "matcher": "run_command",
                "hooks": [{"type": "command", "command": f"{cmd_base} PreToolUse", "timeout": 28}],
            }
        ],
        "PostToolUse": [
            {
                "matcher": "",
                "hooks": [{"type": "command", "command": f"{cmd_base} PostToolUse", "timeout": 2}],
            }
        ],
        "Stop": [{"type": "command", "command": f"{cmd_base} Stop", "timeout": 2}],
    }
    hooks_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[Antigravity] Registered hooks in {hooks_path}")


def install_claude(repo_root: pathlib.Path, py: str) -> None:
    hook_script = repo_root / "hook" / "claude-pet-hook.py"
    settings_path = pathlib.Path.home() / ".claude" / "settings.json"
    settings_path.parent.mkdir(parents=True, exist_ok=True)
    cmd_base = f'"{py}" "{hook_script}"'

    data = json.loads(settings_path.read_text(encoding="utf-8")) if settings_path.exists() else {}
    hooks = data.setdefault("hooks", {})

    def upsert_event(event_name: str, matcher: str, timeout: int) -> None:
        entries = hooks.get(event_name)
        if not isinstance(entries, list):
            entries = []
        # Remove previous gemigravity entries cleanly while preserving user hooks
        cleaned = []
        for entry in entries:
            if not isinstance(entry, dict):
                cleaned.append(entry)
                continue
            sub_hooks = entry.get("hooks") or []
            if any("claude-pet-hook.py" in str(h.get("command", "")) for h in sub_hooks if isinstance(h, dict)):
                continue
            cleaned.append(entry)
        cleaned.append({
            "matcher": matcher,
            "hooks": [{"type": "command", "command": f"{cmd_base} {event_name}", "timeout": timeout}],
        })
        hooks[event_name] = cleaned

    upsert_event("SessionStart", "", 2)
    upsert_event("UserPromptSubmit", "", 2)
    upsert_event("PreToolUse", "*", 28)
    upsert_event("PostToolUse", "*", 2)
    upsert_event("Notification", "", 2)
    upsert_event("Stop", "", 2)

    settings_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[Claude Code] Registered hooks in {settings_path}")


def install_codex(repo_root: pathlib.Path, py: str) -> None:
    hook_script = repo_root / "hook" / "codex-pet-hook.py"
    config_path = pathlib.Path.home() / ".codex" / "config.toml"
    config_path.parent.mkdir(parents=True, exist_ok=True)

    notify_line = f'notify = ["{py}", "{hook_script}"]'
    if config_path.exists():
        content = config_path.read_text(encoding="utf-8")
        if re.search(r"^\s*notify\s*=", content, flags=re.MULTILINE):
            content = re.sub(r"^\s*notify\s*=.*$", notify_line, content, count=1, flags=re.MULTILINE)
        else:
            content = notify_line + "\n" + content
    else:
        content = notify_line + "\n"

    config_path.write_text(content, encoding="utf-8")
    print(f"[OpenAI Codex] Registered notify hook in {config_path}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Install GemiGravity Pet hooks for supported AI coding agents.")
    parser.add_argument("--all", action="store_true", help="Install hooks for Antigravity, Claude Code, and Codex CLI.")
    parser.add_argument("--antigravity", action="store_true", help="Install Antigravity hooks.")
    parser.add_argument("--claude", action="store_true", help="Install Claude Code hooks.")
    parser.add_argument("--codex", action="store_true", help="Install OpenAI Codex CLI notify hook.")
    args = parser.parse_args()

    repo_root = pathlib.Path(__file__).resolve().parent.parent
    py = sys.executable or "python3"

    explicit = args.all or args.antigravity or args.claude or args.codex
    if args.all or args.antigravity or not explicit:
        install_antigravity(repo_root, py)
    if args.all or args.claude or (not explicit and (pathlib.Path.home() / ".claude").exists()):
        install_claude(repo_root, py)
    if args.all or args.codex or (not explicit and (pathlib.Path.home() / ".codex").exists()):
        install_codex(repo_root, py)


if __name__ == "__main__":
    main()
