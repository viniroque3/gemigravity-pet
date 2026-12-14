# GemiGravity Pet Browser Extension (Gemini, Claude & ChatGPT)

Makes your desktop GemiGravity Pet automatically switch skin and animate while you use **Gemini** (`gemini.google.com`, `aistudio.google.com`), **Claude** (`claude.ai`), or **ChatGPT** (`chatgpt.com`) in Chrome, Arc, Brave, or Edge — no API key required.

## Install (Unpacked)

1. Open `chrome://extensions` (or `arc://extensions` / `brave://extensions`).
2. Enable **Developer mode** (top right).
3. Click **Load unpacked** and select this `browser-extension/` folder.
4. Open `https://gemini.google.com`, `https://claude.ai`, or `https://chatgpt.com` while GemiGravity Pet is running.

## Privacy

- Communicates **only** with `http://127.0.0.1:23334/state` on your own machine.
- Never reads or transmits message contents — only checks streaming/thinking/searching UI indicators and uses the browser tab title on completion.
