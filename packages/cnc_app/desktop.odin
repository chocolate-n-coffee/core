package cnc_app

import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"
import ui "cnc:cnc_ui"

@(private)
desktop_canvas :: proc() -> app.Canvas {
	return {
		text_width = proc(c: ^app.Canvas, value: string, size: f32, face: core.Typeface) -> f32 {
			return ui.text_width(cast(^ui.Canvas)c.user, value, size, face)
		},
		line_height = proc(c: ^app.Canvas, size: f32, face: core.Typeface) -> f32 {
			return ui.line_height(cast(^ui.Canvas)c.user, size, face)
		},
		measure_wrapped = proc(c: ^app.Canvas, value: string, size, width: f32, face: core.Typeface) -> core.Size {
			return ui.measure_wrapped(cast(^ui.Canvas)c.user, value, size, width, face)
		},
		text = proc(c: ^app.Canvas, value: string, x, y, size: f32, color: theme.Color, width: f32, face: core.Typeface) {
			ui.text(cast(^ui.Canvas)c.user, value, x, y, size, ui.Color(color), width, face)
		},
		draw_wrapped = proc(c: ^app.Canvas, value: string, bounds: core.Rect, size: f32, color: theme.Color, face: core.Typeface) {
			ui.draw_wrapped(cast(^ui.Canvas)c.user, value, bounds, size, ui.Color(color), face)
		},
		fill = proc(c: ^app.Canvas, r: core.Rect, color: theme.Color) {
			ui.fill(cast(^ui.Canvas)c.user, r, ui.Color(color))
		},
		fill_rounded = proc(c: ^app.Canvas, r: core.Rect, radius: f32, color: theme.Color) {
			ui.fill_rounded(cast(^ui.Canvas)c.user, r, radius, ui.Color(color))
		},
		stroke_rect = proc(c: ^app.Canvas, r: core.Rect, width: f32, color: theme.Color) {
			ui.stroke_rect(cast(^ui.Canvas)c.user, r, width, ui.Color(color))
		},
		set_clip = proc(c: ^app.Canvas, r: core.Rect) { ui.set_clip(cast(^ui.Canvas)c.user, r) },
		clear_clip = proc(c: ^app.Canvas) { ui.clear_clip(cast(^ui.Canvas)c.user) },
	}
}

@(private)
desktop_services :: proc() -> app.Services {
	return {
		read_clipboard = proc(_: ^app.Services) -> (string, bool) { return ui.surface_clipboard_text() },
		write_clipboard = proc(_: ^app.Services, value: string) -> bool { return ui.surface_set_clipboard_text(value) },
		set_text_input = proc(s: ^app.Services, enabled: bool) -> bool {
			return ui.surface_set_text_input(cast(^ui.Surface)s.user, enabled)
		},
		set_text_area = proc(s: ^app.Services, r: core.Rect) -> bool {
			return ui.surface_set_text_input_area(cast(^ui.Surface)s.user, r)
		},
	}
}
