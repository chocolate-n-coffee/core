use gpui::{prelude::*, *};

struct Hello;

impl Render for Hello {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        div().text_size(px(16.)).child("Hello world")
    }
}

fn main() {
    Application::new().run(|cx: &mut App| {
        let dimensions = if std::env::var_os("APPKIT_SIZE").is_some() {
            size(px(402.), px(700.))
        } else {
            size(px(640.), px(480.))
        };
        let bounds = Bounds::centered(None, dimensions, cx);
        cx.open_window(
            WindowOptions {
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                ..Default::default()
            },
            |_, cx| cx.new(|_| Hello),
        )
        .unwrap();
        cx.activate(true);
    });
}
