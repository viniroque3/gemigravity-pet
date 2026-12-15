<p align="center">
  <img src="assets/app-icon-1024.png" width="140" alt="GemiGravity Pet">
</p>

<h1 align="center">GemiGravity Pet</h1>

<p align="center">
  A lightweight, native vector desktop pet fusing the <strong>Gemini</strong> and <strong>Google Antigravity</strong> icons — reacting in real time to your AI coding agent on <strong>macOS</strong>, <strong>Windows</strong>, <strong>Linux</strong>, and <strong>Android</strong>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-Swift%20%2B%20WKWebView-black" alt="macOS">
  <img src="https://img.shields.io/badge/Windows-.NET%208%20%2B%20WebView2-0078D6" alt="Windows">
  <img src="https://img.shields.io/badge/Linux-GTK3%20%2B%20WebKit2GTK-FCC624" alt="Linux">
  <img src="https://img.shields.io/badge/Android-Native%20APK-3DDC84" alt="Android">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License">
</p>

---

## Features

- **Crisp Retina Vector Artwork**: Animated SVG combining the Antigravity delta-arch body, Gemini 4-point sparkle crown, and true 3D depth-sorted orbital particles (passing behind and in front of the mascot).
- **10 Real-Time Animated States**: Driven directly by Google Antigravity lifecycle hooks (`~/.gemini/config/hooks.json`).
- **Rounded Command Bar + Native Voice**: Click the pet to open a Spotlight-style rounded input pill, type or dictate commands using native OS speech recognition, and dispatch prompts straight to `agy`.
- **2 Most Recent Topics Picker**: Before running a prompt, pick one of your 2 most recent active Antigravity conversations or click **+ Open new topic**.
- **Native File Drag-and-Drop**: Drag files or folders onto the pet to attach them as removable chips and automatically grant workspace access via `--add-dir`.
- **Interactive Approval Cards**: Potentially destructive commands (`sudo`, `git push`, `rm -rf`, etc.) pop up a plain-English **Allow / Deny** card right above the pet without interrupting routine builds.
- **Personalized Task Completion**: Announces your first name and a short summary of the finished task when a turn completes.
- **Mobile Remote Control (QR Code + Native Android APK)**: Opt-in token-protected `/mobile` web app with native QR Code pairing, Bonjour/mDNS (`_gemigravity._tcp`) auto-discovery, and a native Android app featuring background notifications with direct **Allow / Deny** action buttons.
- **Desktop Polish**: Real-time cursor eye tracking, smooth dragging, 3 sizes (Small / Medium / Large), Mini Mode (edge peek), Do Not Disturb (DND), and menu bar / system tray controls.

---

## Animation Gallery

All 10 animations automatically adapt to the active skin (**Antigravity**, **Claude Code / Clauddy**, and **ChatGPT**):

| State | Antigravity | Claude Code (Clauddy) | ChatGPT | Trigger | Quick Command |
| :--- | :---: | :---: | :---: | :--- | :--- |
| **Idle** | <img src="docs/previews/state-idle.gif" width="84" alt="Antigravity Idle"> | <img src="docs/previews/claude-state-idle.gif" width="84" alt="Claude Idle"> | <img src="docs/previews/chatgpt-state-idle.gif" width="84" alt="ChatGPT Idle"> | Levitating smoothly, tracking your cursor with its eyes, and blinking naturally | `/idle` |
| **Thinking** | <img src="docs/previews/state-thinking.gif" width="84" alt="Antigravity Thinking"> | <img src="docs/previews/claude-state-thinking.gif" width="84" alt="Claude Thinking"> | <img src="docs/previews/chatgpt-state-thinking.gif" width="84" alt="ChatGPT Thinking"> | `PreInvocation` — swings a little mallet side to side with spinning logo crown | `/think` |
| **Working** | <img src="docs/previews/state-working.gif" width="84" alt="Antigravity Working"> | <img src="docs/previews/claude-state-working.gif" width="84" alt="Claude Working"> | <img src="docs/previews/chatgpt-state-working.gif" width="84" alt="ChatGPT Working"> | `PostToolUse` — running tools (commands, reading/editing files) | `/work` |
| **Planning** | <img src="docs/previews/state-planning.gif" width="84" alt="Antigravity Planning"> | <img src="docs/previews/claude-state-planning.gif" width="84" alt="Claude Planning"> | <img src="docs/previews/chatgpt-state-planning.gif" width="84" alt="ChatGPT Planning"> | Writing an implementation plan — blueprint clipboard & sketching pencil | `/plan` |
| **Subagents (Swarm)** | <img src="docs/previews/state-swarm.gif" width="84" alt="Antigravity Swarm"> | <img src="docs/previews/claude-state-swarm.gif" width="84" alt="Claude Swarm"> | <img src="docs/previews/chatgpt-state-swarm.gif" width="84" alt="ChatGPT Swarm"> | Orchestrating subagents — conductor baton + 3 skin-matched builder subagents in yellow hard hats | `/swarm` |
| **Searching Web** | <img src="docs/previews/state-searching.gif" width="84" alt="Antigravity Searching"> | <img src="docs/previews/claude-state-searching.gif" width="84" alt="Claude Searching"> | <img src="docs/previews/chatgpt-state-searching.gif" width="84" alt="ChatGPT Searching"> | Web research — wireframe globe with pulsing radar + sweeping magnifying glass | `/search` |
| **Needs Approval** | <img src="docs/previews/state-approval.gif" width="84" alt="Antigravity Approval"> | <img src="docs/previews/claude-state-approval.gif" width="84" alt="Claude Approval"> | <img src="docs/previews/chatgpt-state-approval.gif" width="84" alt="ChatGPT Approval"> | Sensitive command — blinking amber shield + interactive **Allow / Deny** card | `/approval` |
| **Happy** | <img src="docs/previews/state-happy.gif" width="84" alt="Antigravity Happy"> | <img src="docs/previews/claude-state-happy.gif" width="84" alt="Claude Happy"> | <img src="docs/previews/chatgpt-state-happy.gif" width="84" alt="ChatGPT Happy"> | `Stop` — joyful bounce, sparkles, and concise finished topic notice | `/happy` |
| **Error** | <img src="docs/previews/state-error.gif" width="84" alt="Antigravity Error"> | <img src="docs/previews/claude-state-error.gif" width="84" alt="Claude Error"> | <img src="docs/previews/chatgpt-state-error.gif" width="84" alt="ChatGPT Error"> | Tool failure — `X X` eyes, shake, and blinking red alert triangle above head | `/error` |
| **Sleeping** | <img src="docs/previews/state-sleeping.gif" width="84" alt="Antigravity Sleeping"> | <img src="docs/previews/claude-state-sleeping.gif" width="84" alt="Claude Sleeping"> | <img src="docs/previews/chatgpt-state-sleeping.gif" width="84" alt="ChatGPT Sleeping"> | Inactivity — closed eyes and floating `z Z Z` rising above head | `/sleep` |

---

## Installation

### 1. Register Antigravity Lifecycle Hooks (All Platforms)

```bash
git clone https://github.com/viniroque3/gemigravity-pet.git
cd gemigravity-pet
python3 scripts/install-hooks.py
```

The installer safely merges `"gemigravity-pet"` into `~/.gemini/config/hooks.json` without overwriting any existing hooks.

---

### macOS (Native Swift + AppKit + WKWebView)

**Requirements:** macOS 13+, Xcode Command Line Tools (`swiftc`), Python 3.

```bash
chmod +x build.sh
./build.sh
cp -R dist/GemiGravityPet.app /Applications/GemiGravityPet.app
open /Applications/GemiGravityPet.app
```

> On first microphone use, macOS will prompt for **Microphone** and **Speech Recognition** permissions.

---

### Windows (100% Native Rust — Zero WebView2)

**Requirements:** Windows 10/11 and [Rust](https://rustup.rs/) (`cargo`). Produces a single ~5 MB native `.exe` using ~15–25 MB RAM.

```powershell
.\windows\build.ps1
.\dist\GemiGravityPet-windows-x64.exe
```

---

### Linux (GTK3 + WebKit2GTK)

**Requirements (Debian/Ubuntu):**

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1
```

**Install & run:**

```bash
chmod +x linux/install.sh
./linux/install.sh
python3 linux/gemigravity_pet.py
```

---

### Android (Native APK)

**Requirements:** JDK 21, Android SDK 34.

```bash
cd android
./gradlew assembleRelease
# Output: android/app/build/outputs/apk/release/app-release.apk
```

1. On your Mac, right-click the pet (or menu bar `✦`) → **Connect Phone (QR Code)**.
2. Open **GemiGravity Pet** on Android — it auto-discovers your Mac on Wi-Fi via mDNS (`_gemigravity._tcp`), or paste the pairing link once.
3. Enjoy real-time animations, native voice dictation, and lock-screen notifications with **Allow / Deny** actions.

---

## Architecture

```text
gemigravity-pet/
├── web/
│   ├── pet.html                # Desktop animated SVG pet, command bar, attachments & cards
│   └── mobile.html             # Mobile PWA remote control UI
├── Sources/
│   └── main.swift              # Native macOS app (AppKit + WKWebView + NWListener + Speech + QR)
├── build.sh                    # Builds macOS .app bundle with AppIconWhite.icns
├── windows/
│   ├── Cargo.toml              # Native Rust Windows crate (eframe/egui + tiny_http)
│   ├── src/main.rs             # Transparent floating pet, local HTTP server & command dispatch
│   ├── src/pet_renderer.rs     # Native 3 skins + 10 animations + 3D orbit renderer
│   └── build.ps1               # Builds single-file Windows .exe (cargo build --release)
├── linux/
│   ├── gemigravity_pet.py      # Native Linux app (GTK3 + WebKit2GTK + ThreadingHTTPServer)
│   └── install.sh              # Installs Linux .desktop launcher
├── android/
│   └── app/                    # Native Android app (NsdManager mDNS + Foreground Notifications + Voice)
├── hook/
│   └── agy-pet-hook.py         # Google Antigravity lifecycle hook adapter
├── scripts/
│   └── install-hooks.py        # Safe cross-platform hooks.json installer
├── assets/
│   ├── app-icon.svg            # White-background vector app icon
│   ├── app-icon-1024.png       # 1024×1024 PNG icon
│   └── AppIconWhite.icns       # macOS Retina iconset
├── docs/
│   ├── previews/               # Animated GIF previews for all 10 states
│   └── ci-release-template.yml # Cross-platform GitHub Actions template
└── LICENSE
```

---

## Local HTTP API (`127.0.0.1:23334`)

The local hook server listens exclusively on `localhost`:

- `GET /health` — returns `{"status":"ok","app":"gemigravity-pet"}`.
- `POST /state` — updates the live animation state:
  ```json
  { "state": "planning", "label": "Writing implementation plan..." }
  ```
- `POST /permission` — displays the approval card and waits for a decision (`allow`, `deny`, or `ask`):
  ```json
  { "tool": "Terminal command", "detail": "Push commits to Git remote." }
  ```

## Privacy & Security

- Zero tokens, API keys, or personal paths are stored in this repository.
- The default hook server binds strictly to `127.0.0.1`.
- Mobile remote access (port `23335`) is **opt-in** and protected by a fresh per-session random token.
- Routine commands pass through uninterrupted; only potentially destructive patterns trigger interactive pet approval.

## License

[MIT](LICENSE)
