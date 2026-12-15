#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod pet_renderer;

use eframe::egui::{self, Color32, CornerRadius, Frame, RichText, Stroke, Vec2, ViewportCommand};
use pet_renderer::{draw_pet, PetSkin, PetState};
use serde::Deserialize;
use std::path::PathBuf;
use std::process::Command;
use std::sync::{mpsc, Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone, Deserialize)]
struct RecentTopic {
    #[serde(default)]
    id: String,
    #[serde(default)]
    title: String,
    #[serde(default)]
    provider: String,
    #[serde(default)]
    cwd: String,
    #[serde(default)]
    running: bool,
}

struct PendingApproval {
    tool: String,
    detail: String,
    responder: mpsc::Sender<String>,
}

struct SharedState {
    pet_state: PetState,
    label: String,
    skin: PetSkin,
    auto_skin: bool,
    dnd: bool,
    reply_text: Option<String>,
    approval: Option<PendingApproval>,
}

fn topics_file_path() -> Option<PathBuf> {
    dirs::home_dir().map(|h| h.join(".gemini").join("config").join("gemigravity_recent_topics.json"))
}

fn load_recent_topics() -> Vec<RecentTopic> {
    let Some(path) = topics_file_path() else { return vec![]; };
    let Ok(raw) = std::fs::read_to_string(path) else { return vec![]; };
    serde_json::from_str(&raw).unwrap_or_default()
}

fn start_local_http_server(shared: Arc<Mutex<SharedState>>, ctx_holder: Arc<Mutex<Option<egui::Context>>>) {
    thread::spawn(move || {
        let Ok(server) = tiny_http::Server::http("127.0.0.1:23334") else { return; };
        for mut req in server.incoming_requests() {
            let url = req.url().to_string();
            let method = req.method().as_str().to_string();

            let cors_headers = || {
                vec![
                    tiny_http::Header::from_bytes("Content-Type", "application/json").unwrap(),
                    tiny_http::Header::from_bytes("Access-Control-Allow-Origin", "*").unwrap(),
                    tiny_http::Header::from_bytes("Access-Control-Allow-Methods", "GET, POST, OPTIONS").unwrap(),
                    tiny_http::Header::from_bytes("Access-Control-Allow-Headers", "Content-Type").unwrap(),
                ]
            };

            if method == "OPTIONS" {
                let mut resp = tiny_http::Response::empty(204);
                for h in cors_headers() { resp.add_header(h); }
                let _ = req.respond(resp);
                continue;
            }

            if method == "GET" && url.starts_with("/health") {
                let mut resp = tiny_http::Response::from_string(r#"{"status":"ok","app":"gemigravity-pet","platform":"windows-rust"}"#);
                for h in cors_headers() { resp.add_header(h); }
                let _ = req.respond(resp);
                continue;
            }

            let mut body = String::new();
            let _ = req.as_reader().read_to_string(&mut body);
            let parsed: serde_json::Value = serde_json::from_str(&body).unwrap_or_default();

            if method == "POST" && url.starts_with("/state") {
                if let Some(st_str) = parsed.get("state").and_then(|v| v.as_str()) {
                    let lbl = parsed.get("label").and_then(|v| v.as_str()).unwrap_or("").to_string();
                    let prov = parsed.get("provider").and_then(|v| v.as_str());
                    if let Ok(mut s) = shared.lock() {
                        if !s.dnd {
                            s.pet_state = PetState::from_str(st_str);
                            s.label = lbl;
                            if let Some(p) = prov {
                                if s.auto_skin {
                                    s.skin = PetSkin::from_str(p);
                                }
                            }
                        }
                    }
                    if let Ok(guard) = ctx_holder.lock() {
                        if let Some(ctx) = guard.as_ref() { ctx.request_repaint(); }
                    }
                }
                let mut resp = tiny_http::Response::from_string(r#"{"ok":true}"#);
                for h in cors_headers() { resp.add_header(h); }
                let _ = req.respond(resp);
                continue;
            }

            if method == "POST" && url.starts_with("/permission") {
                let tool = parsed.get("tool").and_then(|v| v.as_str()).unwrap_or("Command").to_string();
                let detail = parsed.get("detail").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let (tx, rx) = mpsc::channel();
                {
                    if let Ok(mut s) = shared.lock() {
                        if s.dnd {
                            let _ = tx.send("ask".to_string());
                        } else {
                            s.pet_state = PetState::Approval;
                            s.label = "Approval needed".to_string();
                            s.approval = Some(PendingApproval { tool, detail, responder: tx });
                        }
                    }
                }
                if let Ok(guard) = ctx_holder.lock() {
                    if let Some(ctx) = guard.as_ref() { ctx.request_repaint(); }
                }
                let decision = rx.recv_timeout(Duration::from_secs(24)).unwrap_or_else(|_| "ask".to_string());
                if let Ok(mut s) = shared.lock() {
                    s.approval = None;
                    s.pet_state = if decision == "allow" { PetState::Working } else { PetState::Idle };
                }
                let mut resp = tiny_http::Response::from_string(format!(r#"{{"decision":"{}"}}"#, decision));
                for h in cors_headers() { resp.add_header(h); }
                let _ = req.respond(resp);
                continue;
            }

            let _ = req.respond(tiny_http::Response::from_string(r#"{"ok":true}"#));
        }
    });
}

struct GemiGravityApp {
    shared: Arc<Mutex<SharedState>>,
    ctx_holder: Arc<Mutex<Option<egui::Context>>>,
    start_time: Instant,
    orbit_angle: f32,
    last_frame: Instant,
    cmd_open: bool,
    cmd_input: String,
    topics: Vec<RecentTopic>,
    selected_topic_idx: Option<usize>,
    attachments: Vec<String>,
    pet_size: f32,
}

impl GemiGravityApp {
    fn new(shared: Arc<Mutex<SharedState>>, ctx_holder: Arc<Mutex<Option<egui::Context>>>) -> Self {
        Self {
            shared,
            ctx_holder,
            start_time: Instant::now(),
            orbit_angle: 0.0,
            last_frame: Instant::now(),
            cmd_open: false,
            cmd_input: String::new(),
            topics: load_recent_topics(),
            selected_topic_idx: Some(0),
            attachments: Vec::new(),
            pet_size: 196.0,
        }
    }

    fn dispatch_command(&mut self) {
        let text = self.cmd_input.trim().to_string();
        if text.is_empty() { return; }
        self.cmd_input.clear();
        self.cmd_open = false;

        let lower = text.to_lowercase();
        if lower == "/sleep" || lower == "sleep" {
            if let Ok(mut s) = self.shared.lock() { s.pet_state = PetState::Sleeping; s.label.clear(); }
            return;
        }

        let skin = self.shared.lock().map(|s| s.skin).unwrap_or(PetSkin::Antigravity);
        let topic = self.selected_topic_idx.and_then(|i| self.topics.get(i)).cloned();
        let files = std::mem::take(&mut self.attachments);
        let full_prompt = if files.is_empty() {
            text.clone()
        } else {
            format!("[Attached files]:\n{}\n\n{}", files.join("\n"), text)
        };

        if let Ok(mut s) = self.shared.lock() {
            s.pet_state = PetState::Thinking;
            s.label = format!("{}...", skin.display_name());
        }

        let shared = Arc::clone(&self.shared);
        thread::spawn(move || {
            let output = match skin {
                PetSkin::Antigravity => {
                    let mut args = vec!["--mode".to_string(), "auto".to_string()];
                    if let Some(t) = &topic {
                        if !t.id.is_empty() { args.push("--conversation".into()); args.push(t.id.clone()); }
                    }
                    args.push("-p".into());
                    args.push(full_prompt);
                    Command::new("agy").args(&args).output()
                }
                PetSkin::Claude => Command::new("claude").args(["-p", &full_prompt]).output(),
                PetSkin::ChatGPT => Command::new("codex").args(["exec", &full_prompt]).output(),
            };
            if let Ok(mut s) = shared.lock() {
                match output {
                    Ok(out) if out.status.success() => {
                        let reply = String::from_utf8_lossy(&out.stdout).trim().to_string();
                        s.pet_state = PetState::Happy;
                        s.label = format!("Finished: {}", text.chars().take(36).collect::<String>());
                        if !reply.is_empty() { s.reply_text = Some(reply); }
                    }
                    Ok(out) => {
                        s.pet_state = PetState::Error;
                        s.label = format!("{} error", skin.display_name());
                        let err = String::from_utf8_lossy(&out.stderr).trim().to_string();
                        if !err.is_empty() { s.reply_text = Some(err); }
                    }
                    Err(_) => {
                        s.pet_state = PetState::Error;
                        s.label = format!("{} CLI not found", skin.display_name());
                    }
                }
            }
        });
    }
}

impl eframe::App for GemiGravityApp {
    fn clear_color(&self, _visuals: &egui::Visuals) -> [f32; 4] {
        [0.0, 0.0, 0.0, 0.0]
    }

    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if let Ok(mut guard) = self.ctx_holder.lock() {
            if guard.is_none() { *guard = Some(ctx.clone()); }
        }

        // Dropped files
        ctx.input(|i| {
            for f in &i.raw.dropped_files {
                if let Some(p) = &f.path {
                    self.attachments.push(p.display().to_string());
                    self.cmd_open = true;
                }
            }
        });

        let now = Instant::now();
        let dt = now.duration_since(self.last_frame).as_secs_f32().min(0.08);
        self.last_frame = now;
        let t = self.start_time.elapsed().as_secs_f32();

        let (state, label, skin, has_approval, reply_opt) = {
            let s = self.shared.lock().unwrap();
            (s.pet_state, s.label.clone(), s.skin, s.approval.is_some(), s.reply_text.clone())
        };

        let orbit_speed = match state {
            PetState::Working | PetState::Swarm => 4.4,
            PetState::Thinking | PetState::Planning => 3.0,
            PetState::Sleeping => 0.35,
            _ => 1.5,
        };
        self.orbit_angle = (self.orbit_angle + dt * orbit_speed) % (std::f32::consts::PI * 2.0);
        ctx.request_repaint_after(Duration::from_millis(if state == PetState::Sleeping { 180 } else { 40 }));

        let target_h = if self.cmd_open || has_approval || reply_opt.is_some() { 470.0 } else { self.pet_size + 76.0 };
        ctx.send_viewport_cmd(ViewportCommand::InnerSize(Vec2::new(320.0, target_h)));

        egui::CentralPanel::default()
            .frame(Frame::NONE.fill(Color32::TRANSPARENT))
            .show(ctx, |ui| {
                ui.vertical_centered(|ui| {
                    // 1) Interactive Approval Card
                    if has_approval {
                        let mut decision: Option<&str> = None;
                        Frame::NONE
                            .fill(Color32::from_rgba_unmultiplied(28, 28, 32, 238))
                            .corner_radius(CornerRadius::same(16))
                            .stroke(Stroke::new(1.0, Color32::from_rgb(245, 158, 11)))
                            .inner_margin(12.0)
                            .show(ui, |ui| {
                                ui.set_width(284.0);
                                if let Ok(s) = self.shared.lock() {
                                    if let Some(ap) = &s.approval {
                                        ui.label(RichText::new("Approval Needed").strong().color(Color32::from_rgb(252, 211, 77)));
                                        ui.label(RichText::new(&ap.tool).small().color(Color32::LIGHT_GRAY));
                                        ui.add_space(4.0);
                                        ui.label(RichText::new(&ap.detail).monospace().size(11.5).color(Color32::WHITE));
                                        ui.add_space(8.0);
                                        ui.horizontal(|ui| {
                                            if ui.button(RichText::new("  Deny  ").color(Color32::from_rgb(252, 165, 165))).clicked() {
                                                decision = Some("deny");
                                            }
                                            if ui.button(RichText::new("  Allow  ").strong().color(Color32::from_rgb(110, 231, 183))).clicked() {
                                                decision = Some("allow");
                                            }
                                        });
                                    }
                                }
                            });
                        if let Some(dec) = decision {
                            if let Ok(mut s) = self.shared.lock() {
                                if let Some(ap) = s.approval.take() {
                                    let _ = ap.responder.send(dec.to_string());
                                }
                            }
                        }
                    } else if let Some(reply) = reply_opt {
                        Frame::NONE
                            .fill(Color32::from_rgba_unmultiplied(28, 28, 32, 235))
                            .corner_radius(CornerRadius::same(14))
                            .stroke(Stroke::new(0.8, Color32::from_rgba_unmultiplied(255, 255, 255, 40)))
                            .inner_margin(10.0)
                            .show(ui, |ui| {
                                ui.set_width(284.0);
                                ui.horizontal(|ui| {
                                    ui.label(RichText::new("Reply").strong().small());
                                    if ui.small_button("×").clicked() {
                                        if let Ok(mut s) = self.shared.lock() { s.reply_text = None; }
                                    }
                                });
                                egui::ScrollArea::vertical().max_height(130.0).show(ui, |ui| {
                                    ui.label(RichText::new(reply).size(12.0).color(Color32::WHITE));
                                });
                            });
                    } else if self.cmd_open {
                        // Provider Switcher + Today's Topics + Command Input
                        Frame::NONE
                            .fill(Color32::from_rgba_unmultiplied(28, 28, 32, 238))
                            .corner_radius(CornerRadius::same(16))
                            .stroke(Stroke::new(0.8, Color32::from_rgba_unmultiplied(255, 255, 255, 42)))
                            .inner_margin(10.0)
                            .show(ui, |ui| {
                                ui.set_width(284.0);
                                ui.horizontal(|ui| {
                                    for sk in [PetSkin::Antigravity, PetSkin::Claude, PetSkin::ChatGPT] {
                                        if ui.selectable_label(skin == sk, sk.display_name()).clicked() {
                                            if let Ok(mut s) = self.shared.lock() { s.skin = sk; }
                                        }
                                    }
                                });
                                ui.separator();
                                egui::ScrollArea::vertical().max_height(125.0).show(ui, |ui| {
                                    for (idx, t) in self.topics.iter().enumerate() {
                                        let sel = self.selected_topic_idx == Some(idx);
                                        let dot = if t.running { "● " } else { "" };
                                        let tag = if t.provider == "claude" { "CLD" } else if t.provider == "chatgpt" { "GPT" } else { "AGY" };
                                        if ui.selectable_label(sel, format!("{}{}. {} [{}]", dot, idx + 1, t.title, tag)).clicked() {
                                            self.selected_topic_idx = Some(idx);
                                        }
                                    }
                                    if ui.selectable_label(self.selected_topic_idx.is_none(), "+ Open new topic").clicked() {
                                        self.selected_topic_idx = None;
                                    }
                                });
                                if !self.attachments.is_empty() {
                                    ui.label(RichText::new(format!("📎 {} file(s) attached", self.attachments.len())).small().color(Color32::from_rgb(147, 197, 253)));
                                }
                                ui.add_space(6.0);
                                ui.horizontal(|ui| {
                                    let resp = ui.add(egui::TextEdit::singleline(&mut self.cmd_input).hint_text(format!("Command for {}...", skin.display_name())).desired_width(220.0));
                                    if resp.lost_focus() && ui.input(|i| i.key_pressed(egui::Key::Enter)) {
                                        self.dispatch_command();
                                    }
                                    if ui.button("↑").clicked() {
                                        self.dispatch_command();
                                    }
                                });
                            });
                    } else if state != PetState::Sleeping && !label.is_empty() {
                        Frame::NONE
                            .fill(Color32::from_rgba_unmultiplied(28, 28, 32, 224))
                            .corner_radius(CornerRadius::same(14))
                            .stroke(Stroke::new(0.8, Color32::from_rgba_unmultiplied(255, 255, 255, 36)))
                            .inner_margin(egui::Margin::symmetric(12, 6))
                            .show(ui, |ui| {
                                ui.horizontal(|ui| {
                                    let (dot_r, _) = ui.allocate_exact_size(Vec2::splat(8.0), egui::Sense::hover());
                                    ui.painter().circle_filled(dot_r.center(), 3.8, state.dot_color());
                                    ui.label(RichText::new(&label).size(12.0).color(Color32::WHITE));
                                });
                            });
                    }

                    // 2) Pet Canvas (Bottom)
                    let (pet_rect, pet_resp) = ui.allocate_exact_size(Vec2::splat(self.pet_size), egui::Sense::click_and_drag());
                    let eye_off = ctx.input(|i| i.pointer.hover_pos()).map(|p| {
                        let d = p - pet_rect.center();
                        Vec2::new((d.x / 180.0).clamp(-1.0, 1.0), (d.y / 180.0).clamp(-1.0, 1.0))
                    }).unwrap_or(Vec2::ZERO);
                    let blinking = (t % 3.2) > 3.05;
                    draw_pet(ui.painter(), pet_rect, skin, state, t, self.orbit_angle, eye_off, blinking);

                    if pet_resp.drag_started() {
                        ctx.send_viewport_cmd(ViewportCommand::StartDrag);
                    }
                    if pet_resp.clicked() {
                        self.cmd_open = !self.cmd_open;
                        if self.cmd_open {
                            self.topics = load_recent_topics();
                        }
                    }

                    // Right-click menu
                    pet_resp.context_menu(|ui| {
                        ui.menu_button("Skin & Provider", |ui| {
                            for sk in [PetSkin::Antigravity, PetSkin::Claude, PetSkin::ChatGPT] {
                                if ui.button(sk.display_name()).clicked() {
                                    if let Ok(mut s) = self.shared.lock() { s.skin = sk; }
                                    ui.close_menu();
                                }
                            }
                        });
                        ui.menu_button("Preview State", |ui| {
                            for (name, st) in [
                                ("Idle", PetState::Idle), ("Thinking", PetState::Thinking), ("Working", PetState::Working),
                                ("Planning", PetState::Planning), ("Swarm", PetState::Swarm), ("Searching", PetState::Searching),
                                ("Approval", PetState::Approval), ("Happy", PetState::Happy), ("Error", PetState::Error), ("Sleeping", PetState::Sleeping),
                            ] {
                                if ui.button(name).clicked() {
                                    if let Ok(mut s) = self.shared.lock() { s.pet_state = st; s.label = name.to_string(); }
                                    ui.close_menu();
                                }
                            }
                        });
                        ui.menu_button("Size", |ui| {
                            for (lbl, sz) in [("Small", 160.0), ("Medium", 196.0), ("Large", 232.0)] {
                                if ui.button(lbl).clicked() { self.pet_size = sz; ui.close_menu(); }
                            }
                        });
                        if ui.button("Quit GemiGravity").clicked() {
                            ctx.send_viewport_cmd(ViewportCommand::Close);
                        }
                    });
                });
            });
    }
}

fn main() -> eframe::Result<()> {
    let shared = Arc::new(Mutex::new(SharedState {
        pet_state: PetState::Idle,
        label: "Ready".to_string(),
        skin: PetSkin::Antigravity,
        auto_skin: true,
        dnd: false,
        reply_text: None,
        approval: None,
    }));
    let ctx_holder = Arc::new(Mutex::new(None));
    start_local_http_server(Arc::clone(&shared), Arc::clone(&ctx_holder));

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([320.0, 272.0])
            .with_decorations(false)
            .with_transparent(true)
            .with_always_on_top()
            .with_taskbar(false),
        ..Default::default()
    };

    eframe::run_native(
        "GemiGravity Pet",
        options,
        Box::new(move |_cc| Ok(Box::new(GemiGravityApp::new(shared, ctx_holder)))),
    )
}
