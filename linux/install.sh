#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DESKTOP_DIR="$HOME/.local/share/applications"
mkdir -p "$DESKTOP_DIR"

chmod +x "$ROOT_DIR/linux/gemigravity_pet.py"

cat > "$DESKTOP_DIR/gemigravity-pet.desktop" << EOF
[Desktop Entry]
Type=Application
Name=GemiGravity Pet
Comment=Desktop pet for Google Antigravity & Gemini
Exec=python3 "$ROOT_DIR/linux/gemigravity_pet.py"
Icon=$ROOT_DIR/assets/app-icon-1024.png
Terminal=false
Categories=Development;Utility;
EOF

echo "Installed desktop entry: $DESKTOP_DIR/gemigravity-pet.desktop"
echo "Run now with: python3 \"$ROOT_DIR/linux/gemigravity_pet.py\""
