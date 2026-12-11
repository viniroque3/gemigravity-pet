#!/usr/bin/env python3
"""GemiGravity Pet — Native Linux overlay (GTK3 + WebKit2GTK)."""

import json
import os
import pathlib
import shutil
import subprocess
import threading
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("WebKit2", "4.1")
from gi.repository import Gdk, GLib, Gtk, WebKit2  # noqa: E402

ROOT_DIR = pathlib.Path(__file__).resolve().parent.parent
HTML_PATH = ROOT_DIR / "web" / "pet.html"
TOPICS_FILE = pathlib.Path.home() / ".gemini" / "config" / "gemigravity_recent_topics.json"
PORT = 23334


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
    return os.environ.get("USER", "").strip()


class PetApp:
    def __init__(self) -> None:
        self.user_name = detect_user_name()
        self.dnd_enabled = False
        self.approvals_enabled = True
        self.compact_size = 196
        self.is_expanded = False
        self.pending_approvals: dict[str, tuple[threading.Event, list[str]]] = {}

        self.win = Gtk.Window(type=Gtk.WindowType.TOPLEVEL)
        self.win.set_title("GemiGravity Pet")
        self.win.set_decorated(False)
        self.win.set_keep_above(True)
        self.win.set_skip_taskbar_hint(True)
        self.win.set_skip_pager_hint(True)
        self.win.set_app_paintable(True)
        self.win.stick()

        screen = self.win.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None:
            self.win.set_visual(visual)

        manager = WebKit2.UserContentManager()
        manager.register_script_message_handler("pet")
        manager.connect("script-message-received::pet", self.on_js_message)

        self.webview = WebKit2.WebView.new_with_user_content_manager(manager)
        rgba = Gdk.RGBA(0, 0, 0, 0)
        self.webview.set_background_color(rgba)
        self.webview.load_uri(HTML_PATH.as_uri())

        # Native file drag-and-drop
        self.win.drag_dest_set(
            Gtk.DestDefaults.ALL,
            [Gtk.TargetEntry.new("text/uri-list", 0, 0)],
            Gdk.DragAction.COPY,
        )
        self.win.connect("drag-motion", self.on_drag_motion)
        self.win.connect("drag-leave", self.on_drag_leave)
        self.win.connect("drag-data-received", self.on_drag_data)
        self.win.connect("destroy", Gtk.main_quit)

        self.win.add(self.webview)
        self.resize_window(False)
        self.position_bottom_right()
        self.win.show_all()

        self.start_http_server()

    def position_bottom_right(self) -> None:
        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        geo = monitor.get_geometry()
        w, h = self.win.get_size()
        self.win.move(geo.x + geo.width - w - 20, geo.y + geo.height - h - 40)

    def resize_window(self, expanded: bool) -> None:
        self.is_expanded = expanded
        w = max(324, self.compact_size) if expanded else max(276, self.compact_size)
        h = max(self.compact_size + 220, 400) if expanded else self.compact_size + 88
        self.win.resize(w, h)

    def eval_js(self, code: str) -> None:
        GLib.idle_add(self.webview.evaluate_javascript, code, -1, None, None, None, None, None)

    def on_drag_motion(self, *_args) -> bool:
        self.eval_js("window.GemiGravity && window.GemiGravity.setDragOver(true);")
        return True

    def on_drag_leave(self, *_args) -> None:
        self.eval_js("window.GemiGravity && window.GemiGravity.setDragOver(false);")

    def on_drag_data(self, _widget, _ctx, _x, _y, data, _info, _time) -> None:
        self.eval_js("window.GemiGravity && window.GemiGravity.setDragOver(false);")
        uris = data.get_uris()
        paths = [unquote(urlparse(u).path) for u in uris if u.startswith("file://")]
        if paths:
            self.resize_window(True)
            self.eval_js(f"window.GemiGravity && window.GemiGravity.addAttachments({json.dumps(paths)});")

    def on_js_message(self, _manager, result) -> None:
        try:
            raw = result.get_js_value().to_json(0)
            msg = json.loads(raw)
        except Exception:
            return

        action = msg.get("action")
        if action == "openCommandBar":
            self.resize_window(True)
            self.win.present()
        elif action in ("closeCommandBar", "cancelTopicPicker"):
            self.resize_window(False)
        elif action == "submitCommand":
            self.handle_command(msg.get("text", ""))
        elif action == "executeForTopic":
            self.execute_prompt(
                msg.get("text", ""),
                msg.get("topicId", ""),
                msg.get("topicTitle", ""),
                msg.get("projectId", ""),
                msg.get("cwd", ""),
                msg.get("attachments", []),
            )
        elif action == "approvalDecision":
            req_id = msg.get("requestId", "")
            decision = msg.get("decision", "ask")
            self.resolve_approval(req_id, decision)

    def handle_command(self, text: str) -> None:
        low = text.strip().lower()
        local_map = {
            "/sleep": ("sleeping", ""),
            "/happy": ("happy", f"{self.user_name}, tarefa concluída!" if self.user_name else "Tarefa concluída!"),
            "/think": ("thinking", "Pensando..."),
            "/work": ("working", "Executando..."),
            "/plan": ("planning", "Elaborando plano..."),
            "/swarm": ("swarm", "Comandando subagentes..."),
            "/search": ("searching", "Pesquisando na web..."),
            "/error": ("error", "Erro na tarefa"),
            "/idle": ("idle", "Pronto"),
        }
        if low in local_map:
            st, lbl = local_map[low]
            self.resize_window(False)
            self.eval_js(f"window.GemiGravity && window.GemiGravity.setState({json.dumps(st)}, {json.dumps(lbl)});")
            return

        topics = "[]"
        if TOPICS_FILE.exists():
            try:
                topics = TOPICS_FILE.read_text(encoding="utf-8")
            except Exception:
                topics = "[]"
        self.resize_window(True)
        self.eval_js(f"window.GemiGravity && window.GemiGravity.showTopicPicker({topics}, {json.dumps(text)});")

    def execute_prompt(self, prompt: str, topic_id: str, topic_title: str, project_id: str, cwd: str, attachments: list) -> None:
        self.eval_js(f"window.GemiGravity && window.GemiGravity.setState('thinking', {json.dumps(topic_title or 'Pensando...')});")

        def worker() -> None:
            agy = shutil.which("agy") or str(pathlib.Path.home() / ".local" / "bin" / "agy")
            full_prompt = prompt
            if attachments:
                files_block = "\n".join(f"- {p}" for p in attachments)
                full_prompt = f"[Arquivos anexados]:\n{files_block}\n\n{prompt}"

            args = [agy]
            if project_id and project_id != "outside-of-project":
                args += ["--project", project_id]
            if cwd and os.path.isdir(cwd):
                args += ["--add-dir", cwd]
            for p in attachments:
                d = p if os.path.isdir(p) else str(pathlib.Path(p).parent)
                if os.path.isdir(d):
                    args += ["--add-dir", d]

            res = None
            if topic_id:
                proc = subprocess.run(args + ["--conversation", topic_id, "-p", full_prompt], capture_output=True, text=True)
                if proc.returncode == 0 and proc.stdout.strip():
                    res = proc.stdout.strip()
            if not res:
                proc = subprocess.run(args + ["-p", full_prompt], capture_output=True, text=True)
                res = (proc.stdout or proc.stderr or "").strip()

            if res:
                prefix = f"{self.user_name}, terminei: " if self.user_name else "Terminei: "
                self.eval_js(f"window.GemiGravity && window.GemiGravity.setState('happy', {json.dumps(prefix + prompt[:48])});")
                self.eval_js(f"window.GemiGravity && window.GemiGravity.showReply({json.dumps(res)});")
            else:
                self.eval_js("window.GemiGravity && window.GemiGravity.setState('error', 'Erro ao chamar agy');")

        threading.Thread(target=worker, daemon=True).start()

    def request_approval(self, tool: str, detail: str) -> str:
        if self.dnd_enabled or not self.approvals_enabled:
            return "ask"
        req_id = str(uuid.uuid4())
        ev = threading.Event()
        box = ["ask"]
        self.pending_approvals[req_id] = (ev, box)
        GLib.idle_add(self.resize_window, True)
        self.eval_js(
            f"window.GemiGravity && window.GemiGravity.setState('approval', {json.dumps(f'{self.user_name}, preciso da sua autorização!')});"
            f"window.GemiGravity && window.GemiGravity.showApproval({json.dumps(req_id)}, {json.dumps(tool)}, {json.dumps(detail)}, {json.dumps(self.user_name)});"
        )
        ev.wait(timeout=24.0)
        self.pending_approvals.pop(req_id, None)
        self.eval_js("window.GemiGravity && window.GemiGravity.hideApproval();")
        return box[0]

    def resolve_approval(self, req_id: str, decision: str) -> None:
        entry = self.pending_approvals.pop(req_id, None)
        if entry:
            ev, box = entry
            box[0] = decision
            ev.set()
        self.resize_window(False)

    def start_http_server(self) -> None:
        app = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, format, *args):  # noqa: A002
                pass

            def _send(self, payload: dict) -> None:
                raw = json.dumps(payload).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_GET(self) -> None:
                if self.path == "/health":
                    self._send({"status": "ok", "app": "gemigravity-pet", "platform": "linux"})
                else:
                    self._send({"ok": True})

            def do_POST(self) -> None:
                length = int(self.headers.get("Content-Length", "0"))
                body = json.loads(self.rfile.read(length).decode("utf-8") or "{}")
                if self.path == "/state" and not app.dnd_enabled:
                    st = body.get("state", "idle")
                    lbl = body.get("label", "")
                    app.eval_js(f"window.GemiGravity && window.GemiGravity.setState({json.dumps(st)}, {json.dumps(lbl)});")
                    self._send({"ok": True})
                elif self.path == "/permission":
                    dec = app.request_approval(body.get("tool", "tool"), body.get("detail", ""))
                    self._send({"decision": dec})
                else:
                    self._send({"ok": True})

        server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()


if __name__ == "__main__":
    PetApp()
    Gtk.main()
