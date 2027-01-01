use gpui::{prelude::*, *};
use std::{cell::RefCell, rc::Rc, time::Instant};

struct Scene {
    typing: bool,
    focus: FocusHandle,
    scroll: UniformListScrollHandle,
    text: String,
}

impl Render for Scene {
    fn render(&mut self, _: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let mut root = div()
            .size_full()
            .bg(rgb(0xffffff))
            .text_color(rgb(0x202020))
            .text_size(px(16.))
            .line_height(px(32.))
            .track_focus(&self.focus)
            .on_key_down(cx.listener(|s, e: &KeyDownEvent, _, cx| {
                if e.keystroke.key == "a" {
                    s.text.push('a');
                    cx.stop_propagation();
                    cx.notify();
                }
            }));
        if self.typing {
            for line in self.text.as_bytes().chunks(24) {
                root = root.child(
                    div()
                        .h(px(32.))
                        .child(String::from_utf8(line.to_vec()).unwrap()),
                );
            }
            root.into_any_element()
        } else {
            root.child(
                uniform_list(
                    "records",
                    1_000_000,
                    cx.processor(|_, range: std::ops::Range<usize>, _, _| {
                        range
                            .map(|i| div().h(px(32.)).child(format!("Record {:07}", i + 1)))
                            .collect()
                    }),
                )
                .track_scroll(&self.scroll)
                .size_full(),
            )
            .into_any_element()
        }
    }
}

struct Run {
    scene: Entity<Scene>,
    typing: bool,
    samples: Vec<Instant>,
}

fn advance(run: Rc<RefCell<Run>>, window: &mut Window, cx: &mut App) {
    let now = Instant::now();
    let mut r = run.borrow_mut();
    let n = r.samples.len();
    let scene = r.scene.read(cx);
    if r.typing {
        assert_eq!(scene.text.len(), n);
    } else {
        assert_eq!(
            scene.scroll.0.borrow().base_handle.offset().y,
            px(-64. * n as f32)
        );
    }
    r.samples.push(now);
    if n == 240 {
        for (i, pair) in r.samples.windows(2).enumerate() {
            println!("{},{}", i + 1, (pair[1] - pair[0]).as_nanos());
        }
        cx.quit();
        return;
    }
    if r.typing {
        window.dispatch_keystroke(Keystroke::parse("a").unwrap(), cx);
    } else {
        r.scene
            .read(cx)
            .scroll
            .0
            .borrow()
            .base_handle
            .set_offset(point(px(0.), px(-64. * (n + 1) as f32)));
        cx.notify(r.scene.entity_id());
    }
    drop(r);
    window.on_next_frame(move |w, cx| advance(run, w, cx));
}

fn main() {
    let typing = std::env::args().nth(1).unwrap() == "typing";
    gpui_platform::application().run(move |cx| {
        let bounds = Bounds::centered(None, size(px(1080.), px(720.)), cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                ..Default::default()
            },
            move |window, cx| {
                let focus = cx.focus_handle();
                focus.focus(window, cx);
                let scene = cx.new(|_| Scene {
                    typing,
                    focus,
                    scroll: UniformListScrollHandle::new(),
                    text: String::new(),
                });
                let run = Rc::new(RefCell::new(Run {
                    scene: scene.clone(),
                    typing,
                    samples: Vec::with_capacity(241),
                }));
                window.on_next_frame(move |w, cx| advance(run, w, cx));
                scene
            },
        )
        .detach_and_log_err(cx);
        cx.activate(true);
    });
}
