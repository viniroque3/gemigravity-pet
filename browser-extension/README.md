# GemiGravity Pet Browser Extension (ChatGPT & Claude Web)

Makes your desktop GemiGravity Pet automatically switch skin and animate while you use **ChatGPT** (`chatgpt.com`) or **Claude** (`claude.ai`) in Chrome, Arc, Brave, or Edge — no API key required.

## Install (Unpacked)

1. Open `chrome://extensions` (or `arc://extensions` / `brave://extensions`).
2. Enable **Developer mode** (top right).
3. Click **Load unpacked** and select this `browser-extension/` folder.
4. Open `https://chatgpt.com` or `https://claude.ai` while GemiGravity Pet is running.

## Privacy

- Communicates **only** with `http://127.0.0.1:23334/state` on your own machine.
- Never reads or transmits message contents — only checks whether the page is actively generating a response and uses the browser tab title on completion.
