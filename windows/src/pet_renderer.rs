use eframe::egui::{self, Color32, CornerRadius, Pos2, Rect, Stroke, Vec2};
use std::f32::consts::PI;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum PetState {
    Idle,
    Thinking,
    Working,
    Planning,
    Swarm,
    Searching,
    Approval,
    Happy,
    Error,
    Sleeping,
}

impl PetState {
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "thinking" => Self::Thinking,
            "working" => Self::Working,
            "planning" => Self::Planning,
            "swarm" => Self::Swarm,
            "searching" => Self::Searching,
            "approval" => Self::Approval,
            "happy" => Self::Happy,
            "error" => Self::Error,
            "sleeping" => Self::Sleeping,
            _ => Self::Idle,
        }
    }

    pub fn dot_color(self) -> Color32 {
        match self {
            Self::Idle => Color32::from_rgb(56, 189, 248),
            Self::Thinking => Color32::from_rgb(251, 191, 36),
            Self::Working => Color32::from_rgb(129, 140, 248),
            Self::Planning => Color32::from_rgb(96, 165, 250),
            Self::Swarm => Color32::from_rgb(250, 204, 21),
            Self::Searching | Self::Happy => Color32::from_rgb(52, 211, 153),
            Self::Approval => Color32::from_rgb(245, 158, 11),
            Self::Error => Color32::from_rgb(239, 68, 68),
            Self::Sleeping => Color32::from_rgb(148, 163, 184),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum PetSkin {
    Antigravity,
    Claude,
    ChatGPT,
}

impl PetSkin {
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "claude" => Self::Claude,
            "chatgpt" | "codex" => Self::ChatGPT,
            _ => Self::Antigravity,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Antigravity => "antigravity",
            Self::Claude => "claude",
            Self::ChatGPT => "chatgpt",
        }
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Antigravity => "Antigravity",
            Self::Claude => "Claude Code",
            Self::ChatGPT => "ChatGPT",
        }
    }
}

struct Palette {
    body: Color32,
    body_dark: Color32,
    rim: Color32,
    visor: Color32,
    eye: Color32,
    orbit: Color32,
    p1: Color32,
    p2: Color32,
    crown: Color32,
    paw: Color32,
}

fn palette(skin: PetSkin) -> Palette {
    match skin {
        PetSkin::Claude => Palette {
            body: Color32::from_rgb(217, 119, 87),
            body_dark: Color32::from_rgb(168, 74, 47),
            rim: Color32::from_rgba_unmultiplied(255, 247, 237, 180),
            visor: Color32::from_rgb(30, 19, 16),
            eye: Color32::from_rgb(253, 224, 138),
            orbit: Color32::from_rgb(245, 158, 108),
            p1: Color32::from_rgb(253, 230, 138),
            p2: Color32::from_rgb(253, 186, 116),
            crown: Color32::from_rgb(245, 158, 108),
            paw: Color32::from_rgb(229, 131, 91),
        },
        PetSkin::ChatGPT => Palette {
            body: Color32::from_rgb(16, 163, 127),
            body_dark: Color32::from_rgb(6, 95, 70),
            rim: Color32::from_rgba_unmultiplied(236, 253, 245, 180),
            visor: Color32::from_rgb(6, 26, 20),
            eye: Color32::from_rgb(167, 243, 208),
            orbit: Color32::from_rgb(52, 211, 153),
            p1: Color32::from_rgb(167, 243, 208),
            p2: Color32::from_rgb(110, 231, 183),
            crown: Color32::from_rgb(52, 211, 153),
            paw: Color32::from_rgb(25, 195, 125),
        },
        PetSkin::Antigravity => Palette {
            body: Color32::from_rgb(94, 114, 255),
            body_dark: Color32::from_rgb(66, 133, 244),
            rim: Color32::from_rgba_unmultiplied(255, 255, 255, 175),
            visor: Color32::from_rgb(11, 18, 36),
            eye: Color32::from_rgb(147, 229, 255),
            orbit: Color32::from_rgb(96, 165, 250),
            p1: Color32::from_rgb(224, 242, 254),
            p2: Color32::from_rgb(221, 214, 254),
            crown: Color32::from_rgb(139, 92, 246),
            paw: Color32::from_rgb(96, 165, 250),
        },
    }
}

pub fn draw_pet(
    painter: &egui::Painter,
    rect: Rect,
    skin: PetSkin,
    state: PetState,
    t: f32,
    orbit_angle: f32,
    eye_offset: Vec2,
    blinking: bool,
) {
    let pal = palette(skin);
    let scale = rect.width().min(rect.height()) / 200.0;
    let origin = rect.center() - Vec2::splat(100.0 * scale);
    let pt = |x: f32, y: f32| Pos2::new(origin.x + x * scale, origin.y + y * scale);

    let float_y = match state {
        PetState::Happy => -(t * 5.0).sin().abs() * 12.0,
        PetState::Error => 0.0,
        PetState::Sleeping => (t * 1.4).sin() * 2.0 + 4.0,
        _ => (t * 2.2).sin() * 4.5,
    };
    let shake_x = if state == PetState::Error {
        (t * 16.0).sin() * 4.5
    } else {
        0.0
    };
    let mpt = |x: f32, y: f32| pt(x + shake_x, y + float_y);

    // Ground shadow
    painter.circle_filled(
        pt(100.0, 175.0),
        28.0 * scale,
        Color32::from_rgba_unmultiplied(pal.body.r(), pal.body.g(), pal.body.b(), 52),
    );

    // 1) Back half of orbital ring + behind particles
    draw_orbit(painter, &mpt, scale, pal.orbit, false, state == PetState::Sleeping);
    draw_orbit_particles(painter, &mpt, scale, orbit_angle, pal.p1, pal.p2, false);

    // 2) Pet Body (3 distinct logo-based silhouettes)
    match skin {
        PetSkin::Claude => {
            // 4 stubby Clauddy legs
            for lx in [64.0, 83.0, 106.0, 125.0] {
                painter.rect_filled(
                    Rect::from_min_max(mpt(lx, 136.0), mpt(lx + 11.0, 155.0)),
                    CornerRadius::same((5.0 * scale) as u8),
                    pal.body_dark,
                );
            }
            // Side nubs
            for nx in [42.0, 142.0] {
                painter.rect_filled(
                    Rect::from_min_max(mpt(nx, 96.0), mpt(nx + 16.0, 120.0)),
                    CornerRadius::same((7.0 * scale) as u8),
                    pal.body,
                );
            }
            // Rounded boxy Clauddy body
            let body_rect = Rect::from_min_max(mpt(52.0, 70.0), mpt(148.0, 144.0));
            painter.rect_filled(body_rect, CornerRadius::same((20.0 * scale) as u8), pal.body);
            painter.rect_stroke(body_rect, CornerRadius::same((20.0 * scale) as u8), Stroke::new(2.0 * scale, pal.rim), egui::StrokeKind::Inside);
        }
        PetSkin::ChatGPT => {
            let body_rect = Rect::from_min_max(mpt(52.0, 62.0), mpt(148.0, 148.0));
            painter.rect_filled(body_rect, CornerRadius::same((36.0 * scale) as u8), pal.body);
            painter.rect_stroke(body_rect, CornerRadius::same((36.0 * scale) as u8), Stroke::new(2.0 * scale, pal.rim), egui::StrokeKind::Inside);
        }
        PetSkin::Antigravity => {
            let body_rect = Rect::from_min_max(mpt(52.0, 60.0), mpt(148.0, 148.0));
            painter.rect_filled(body_rect, CornerRadius::same((42.0 * scale) as u8), pal.body);
            painter.rect_stroke(body_rect, CornerRadius::same((42.0 * scale) as u8), Stroke::new(2.0 * scale, pal.rim), egui::StrokeKind::Inside);
        }
    }

    // Visor
    let visor_rect = Rect::from_min_max(mpt(65.0, 92.0), mpt(135.0, 128.0));
    painter.rect_filled(visor_rect, CornerRadius::same((18.0 * scale) as u8), pal.visor);
    painter.rect_stroke(visor_rect, CornerRadius::same((18.0 * scale) as u8), Stroke::new(1.4 * scale, pal.rim), egui::StrokeKind::Inside);

    // Eyes
    match state {
        PetState::Happy => {
            let col = Color32::from_rgb(110, 231, 183);
            for bx in [84.0, 116.0] {
                painter.line_segment([mpt(bx - 7.0, 113.0), mpt(bx, 105.0)], Stroke::new(3.2 * scale, col));
                painter.line_segment([mpt(bx, 105.0), mpt(bx + 7.0, 113.0)], Stroke::new(3.2 * scale, col));
            }
        }
        PetState::Error => {
            let col = Color32::from_rgb(252, 165, 165);
            for bx in [84.0, 116.0] {
                painter.line_segment([mpt(bx - 5.0, 104.0), mpt(bx + 5.0, 116.0)], Stroke::new(3.2 * scale, col));
                painter.line_segment([mpt(bx + 5.0, 104.0), mpt(bx - 5.0, 116.0)], Stroke::new(3.2 * scale, col));
            }
        }
        PetState::Sleeping => {
            for bx in [84.0, 116.0] {
                painter.line_segment([mpt(bx - 6.0, 111.0), mpt(bx + 6.0, 111.0)], Stroke::new(2.8 * scale, pal.p1));
            }
        }
        _ => {
            let eh = if blinking { 2.5 } else { 15.0 };
            let ey = 110.0 - eh / 2.0 + eye_offset.y * 4.0;
            let ex_off = eye_offset.x * 6.0;
            for bx in [78.0, 110.0] {
                let er = Rect::from_min_max(mpt(bx + ex_off, ey), mpt(bx + ex_off + 12.0, ey + eh));
                painter.rect_filled(er, CornerRadius::same((6.0 * scale) as u8), pal.eye);
                if !blinking {
                    painter.circle_filled(mpt(bx + ex_off + 4.2, ey + 4.2), 2.1 * scale, Color32::WHITE);
                }
            }
        }
    }

    // Working equalizer bars
    if state == PetState::Working {
        for (i, bx) in [93.0, 98.4, 103.8].iter().enumerate() {
            let bh = 4.0 + 7.0 * (t * 6.0 + i as f32 * 1.4).sin().abs();
            painter.rect_filled(Rect::from_min_max(mpt(*bx, 125.0 - bh), mpt(*bx + 3.2, 125.0)), CornerRadius::same(2), pal.orbit);
        }
    }

    // Crown / Error Triangle / Approval Shield
    if state == PetState::Error {
        if (t * 7.0).sin() > -0.3 {
            let tri = vec![mpt(100.0, 16.0), mpt(122.0, 54.0), mpt(78.0, 54.0)];
            painter.add(egui::Shape::convex_polygon(tri, Color32::from_rgb(239, 68, 68), Stroke::new(2.0 * scale, Color32::WHITE)));
            painter.line_segment([mpt(100.0, 28.0), mpt(100.0, 42.0)], Stroke::new(3.5 * scale, Color32::WHITE));
            painter.circle_filled(mpt(100.0, 48.0), 2.5 * scale, Color32::WHITE);
        }
    } else if state == PetState::Approval {
        if (t * 6.0).sin() > -0.35 {
            let shield = vec![mpt(100.0, 15.0), mpt(118.0, 23.0), mpt(114.0, 46.0), mpt(100.0, 58.0), mpt(86.0, 46.0), mpt(82.0, 23.0)];
            painter.add(egui::Shape::convex_polygon(shield, Color32::from_rgb(245, 158, 11), Stroke::new(2.0 * scale, Color32::from_rgb(254, 243, 199))));
            painter.line_segment([mpt(100.0, 26.0), mpt(100.0, 40.0)], Stroke::new(3.5 * scale, Color32::from_rgb(28, 25, 23)));
            painter.circle_filled(mpt(100.0, 46.0), 2.5 * scale, Color32::from_rgb(28, 25, 23));
        }
    } else {
        draw_crown(painter, &mpt, scale, skin, pal.crown, t, state);
    }

    // 3) Front half of orbital ring + front particles
    draw_orbit(painter, &mpt, scale, pal.orbit, true, state == PetState::Sleeping);
    draw_orbit_particles(painter, &mpt, scale, orbit_angle, pal.p1, pal.p2, true);

    // 4) State props
    match state {
        PetState::Thinking => {
            let swing = (t * 4.5).sin() * 0.7;
            let pivot = mpt(100.0, 124.0);
            let dir = Vec2::new(swing.sin(), -swing.cos());
            let head_c = pivot + dir * (48.0 * scale);
            painter.line_segment([pivot, head_c], Stroke::new(5.0 * scale, Color32::from_rgb(217, 119, 6)));
            let perp = Vec2::new(-dir.y, dir.x);
            painter.line_segment([head_c - perp * (16.0 * scale), head_c + perp * (16.0 * scale)], Stroke::new(11.0 * scale, Color32::from_rgb(209, 213, 219)));
            painter.circle_filled(pivot, 6.5 * scale, pal.paw);
        }
        PetState::Planning => {
            let bp = Rect::from_min_max(mpt(136.0, 54.0), mpt(178.0, 106.0));
            painter.rect_filled(bp, CornerRadius::same((6.0 * scale) as u8), Color32::from_rgb(29, 78, 216));
            for ly in [68.0, 78.0, 88.0] {
                painter.line_segment([mpt(144.0, ly), mpt(170.0, ly)], Stroke::new(2.0 * scale, Color32::from_rgb(219, 234, 254)));
            }
            let px = 158.0 + (t * 6.0).sin() * 6.0;
            let py = 84.0 + (t * 6.0).cos() * 4.0;
            painter.line_segment([mpt(px, py), mpt(px + 13.0, py - 13.0)], Stroke::new(3.8 * scale, Color32::from_rgb(250, 204, 21)));
        }
        PetState::Swarm => {
            // Conductor baton + 3 skin-matched mini builder subagents
            let baton_tip = mpt(176.0, 82.0 + (t * 7.0).sin() * 10.0);
            painter.line_segment([mpt(148.0, 116.0), baton_tip], Stroke::new(3.0 * scale, Color32::WHITE));
            painter.circle_filled(baton_tip, 3.5 * scale, Color32::from_rgb(250, 204, 21));
            painter.circle_filled(mpt(148.0, 116.0), 5.0 * scale, pal.paw);
            for (sx, sy, sw, sh) in [
                (20.0, 132.0 + (t * 4.5).sin() * 4.0, 26.0, 24.0),
                (156.0, 132.0 + (t * 4.5).cos() * 4.0, 26.0, 24.0),
                (26.0, 76.0 + (t * 4.0 + 1.0).sin() * 4.0, 22.0, 20.0),
            ] {
                if skin == PetSkin::Claude {
                    for i in 0..4 {
                        let lx = sx + 3.0 + i as f32 * ((sw - 9.0) / 3.0);
                        painter.rect_filled(Rect::from_min_max(mpt(lx, sy + sh - 2.0), mpt(lx + 3.0, sy + sh + 3.5)), CornerRadius::same(1), pal.body_dark);
                    }
                }
                painter.rect_filled(Rect::from_min_max(mpt(sx, sy), mpt(sx + sw, sy + sh)), CornerRadius::same((7.0 * scale) as u8), pal.body);
                painter.rect_filled(Rect::from_min_max(mpt(sx + 4.0, sy + 7.0), mpt(sx + sw - 4.0, sy + sh - 7.0)), CornerRadius::same((4.0 * scale) as u8), pal.visor);
                painter.circle_filled(mpt(sx + sw * 0.34, sy + sh * 0.5), 1.8 * scale, pal.p1);
                painter.circle_filled(mpt(sx + sw * 0.66, sy + sh * 0.5), 1.8 * scale, pal.p1);
                // Yellow hard hat
                painter.rect_filled(Rect::from_min_max(mpt(sx + 1.0, sy - 8.0), mpt(sx + sw - 1.0, sy + 2.0)), CornerRadius::same((6.0 * scale) as u8), Color32::from_rgb(250, 204, 21));
                painter.rect_filled(Rect::from_min_max(mpt(sx - 3.0, sy), mpt(sx + sw + 3.0, sy + 4.0)), CornerRadius::same(2), Color32::from_rgb(234, 179, 8));
            }
        }
        PetState::Searching => {
            painter.circle_filled(mpt(42.0, 68.0), 13.0 * scale, Color32::from_rgb(15, 23, 42));
            painter.circle_stroke(mpt(42.0, 68.0), 13.0 * scale, Stroke::new(1.8 * scale, Color32::from_rgb(56, 189, 248)));
            let lx = 128.0 + (t * 4.0).sin() * 12.0;
            let ly = 114.0 + (t * 4.0).cos() * 7.0;
            painter.line_segment([mpt(lx + 11.0, ly + 11.0), mpt(lx + 26.0, ly + 26.0)], Stroke::new(5.0 * scale, Color32::from_rgb(203, 213, 225)));
            painter.circle_filled(mpt(lx, ly), 16.0 * scale, Color32::from_rgba_unmultiplied(56, 189, 248, 55));
            painter.circle_stroke(mpt(lx, ly), 16.0 * scale, Stroke::new(3.2 * scale, Color32::from_rgb(226, 232, 240)));
        }
        PetState::Sleeping => {
            for (ch, x, y, sz, off) in [("z", 122.0, 54.0, 12.0, 0.0_f32), ("Z", 134.0, 38.0, 15.0, 0.33), ("Z", 148.0, 22.0, 18.0, 0.66)] {
                let p = (t * 0.45 + off).fract();
                let a = ((p * PI).sin() * 230.0) as u8;
                painter.text(
                    mpt(x + p * 8.0, y - p * 14.0),
                    egui::Align2::CENTER_CENTER,
                    ch,
                    egui::FontId::proportional(sz * scale),
                    Color32::from_rgba_unmultiplied(255, 255, 255, a),
                );
            }
        }
        _ => {}
    }
}

fn draw_orbit(painter: &egui::Painter, mpt: &dyn Fn(f32, f32) -> Pos2, scale: f32, color: Color32, front: bool, sleeping: bool) {
    let alpha = if sleeping { 55 } else if front { 190 } else { 95 };
    let stroke = Stroke::new(2.8 * scale, Color32::from_rgba_unmultiplied(color.r(), color.g(), color.b(), alpha));
    let mut pts = Vec::with_capacity(25);
    let (a0, a1) = if front { (0.0, PI) } else { (PI, 2.0 * PI) };
    for i in 0..=24 {
        let a = a0 + (a1 - a0) * (i as f32 / 24.0);
        pts.push(mpt(100.0 + 74.0 * a.cos(), 112.0 + 24.0 * a.sin()));
    }
    painter.add(egui::Shape::line(pts, stroke));
}

fn draw_orbit_particles(painter: &egui::Painter, mpt: &dyn Fn(f32, f32) -> Pos2, scale: f32, angle: f32, p1: Color32, p2: Color32, front: bool) {
    for (a, base_r, col) in [(angle, 4.5_f32, p1), (angle + PI, 3.3, p2)] {
        let d = a.sin();
        if (front && d < 0.0) || (!front && d >= 0.0) { continue; }
        let r = base_r * (0.76 + 0.28 * ((d + 1.0) / 2.0)) * scale;
        painter.circle_filled(mpt(100.0 + 74.0 * a.cos(), 112.0 + 24.0 * a.sin()), r, col);
    }
}

fn draw_crown(painter: &egui::Painter, mpt: &dyn Fn(f32, f32) -> Pos2, scale: f32, skin: PetSkin, color: Color32, t: f32, state: PetState) {
    let rot = if state == PetState::Thinking { t * 2.4 } else { 0.0 };
    let pulse = 1.0 + 0.07 * (t * 2.2).sin();
    let c = mpt(100.0, 44.0);
    match skin {
        PetSkin::Claude => {
            for i in 0..6 {
                let a = rot + (i as f32) * (PI / 6.0);
                let len = if i % 2 == 0 { 17.0 } else { 15.0 } * pulse * scale;
                let v = Vec2::new(a.cos() * len, a.sin() * len);
                painter.line_segment([c - v, c + v], Stroke::new(3.4 * scale, color));
            }
            painter.circle_filled(c, 4.6 * scale, Color32::from_rgb(255, 247, 237));
        }
        PetSkin::ChatGPT => {
            for i in 0..6 {
                let a = rot + (i as f32) * (PI / 3.0);
                let petal_c = c + Vec2::new(a.cos(), a.sin()) * (8.5 * pulse * scale);
                painter.circle_stroke(petal_c, 7.5 * pulse * scale, Stroke::new(2.6 * scale, color));
            }
            painter.circle_filled(c, 4.4 * scale, Color32::from_rgb(236, 253, 245));
        }
        PetSkin::Antigravity => {
            let r = 21.0 * pulse * scale;
            let ri = 6.0 * pulse * scale;
            let mut pts = Vec::with_capacity(8);
            for i in 0..8 {
                let a = rot + (i as f32) * (PI / 4.0) - PI / 2.0;
                let rad = if i % 2 == 0 { r } else { ri };
                pts.push(c + Vec2::new(a.cos() * rad, a.sin() * rad));
            }
            painter.add(egui::Shape::convex_polygon(pts, color, Stroke::new(1.0 * scale, Color32::WHITE)));
        }
    }
}
