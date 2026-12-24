package cnc_ui

import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

desktop_canvas :: proc() -> app.Canvas {
	return {
		text_width = proc(c: ^app.Canvas, value: string, size: f32, face: core.Typeface) -> f32 {
			return text_width(cast(^Canvas)c.user, value, size, face)
		},
		line_height = proc(c: ^app.Canvas, size: f32, face: core.Typeface) -> f32 {
			return line_height(cast(^Canvas)c.user, size, face)
		},
		measure_wrapped = proc(c: ^app.Canvas, value: string, size, width: f32, face: core.Typeface) -> core.Size {
			return measure_wrapped(cast(^Canvas)c.user, value, size, width, face)
		},
		text = proc(c: ^app.Canvas, value: string, x, y, size: f32, color: theme.Color, width: f32, face: core.Typeface) {
			text(cast(^Canvas)c.user, value, x, y, size, Color(color), width, face)
		},
		draw_wrapped = proc(c: ^app.Canvas, value: string, bounds: core.Rect, size: f32, color: theme.Color, face: core.Typeface) {
			draw_wrapped(cast(^Canvas)c.user, value, bounds, size, Color(color), face)
		},
		fill = proc(c: ^app.Canvas, r: core.Rect, color: theme.Color) {
			fill(cast(^Canvas)c.user, r, Color(color))
		},
		fill_rounded = proc(c: ^app.Canvas, r: core.Rect, radius: f32, color: theme.Color) {
			fill_rounded(cast(^Canvas)c.user, r, radius, Color(color))
		},
		stroke_rect = proc(c: ^app.Canvas, r: core.Rect, width: f32, color: theme.Color) {
			stroke_rect(cast(^Canvas)c.user, r, width, Color(color))
		},
		set_clip = proc(c: ^app.Canvas, r: core.Rect) { set_clip(cast(^Canvas)c.user, r) },
		clear_clip = proc(c: ^app.Canvas) { clear_clip(cast(^Canvas)c.user) },
	}
}

desktop_services :: proc() -> app.Services {
	return {
		read_clipboard = proc(_: ^app.Services) -> (string, bool) { return surface_clipboard_text() },
		write_clipboard = proc(_: ^app.Services, value: string) -> bool { return surface_set_clipboard_text(value) },
		set_text_input = proc(s: ^app.Services, enabled: bool) -> bool {
			return surface_set_text_input(cast(^Surface)s.user, enabled)
		},
		set_text_area = proc(s: ^app.Services, r: core.Rect) -> bool {
			return surface_set_text_input_area(cast(^Surface)s.user, r)
		},
	}
}
