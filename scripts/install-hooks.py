#!/usr/bin/env python3
"""Safely register GemiGravity Pet lifecycle hooks in ~/.gemini/config/hooks.json."""

import json
import pathlib
import sys


def main() -> None:
    repo_root = pathlib.Path(__file__).resolve().parent.parent
    hook_script = repo_root / "hook" / "agy-pet-hook.py"
    hooks_path = pathlib.Path.home() / ".gemini" / "config" / "hooks.json"
    hooks_path.parent.mkdir(parents=True, exist_ok=True)

    py = sys.executable or "python3"
    cmd_base = f'"{py}" "{hook_script}"'

    if hooks_path.exists():
        data = json.loads(hooks_path.read_text(encoding="utf-8"))
    else:
        data = {}

    data["gemigravity-pet"] = {
        "SessionStart": [
            {"type": "command", "command": f"{cmd_base} SessionStart", "timeout": 2}
        ],
        "PreInvocation": [
            {"type": "command", "command": f"{cmd_base} PreInvocation", "timeout": 2}
        ],
        "PreToolUse": [
            {
                "matcher": "run_command",
                "hooks": [
                    {"type": "command", "command": f"{cmd_base} PreToolUse", "timeout": 28}
                ],
            }
        ],
        "PostToolUse": [
            {
                "matcher": "",
                "hooks": [
                    {"type": "command", "command": f"{cmd_base} PostToolUse", "timeout": 2}
                ],
            }
        ],
        "Stop": [
            {"type": "command", "command": f"{cmd_base} Stop", "timeout": 2}
        ],
    }

    hooks_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Registered gemigravity-pet hooks in {hooks_path}")


if __name__ == "__main__":
    main()
