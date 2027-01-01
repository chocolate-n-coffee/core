package application

import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

// The host owns user and keeps it valid between frames for input hit testing.
// All coordinates and measurements are in logical units.
Canvas :: struct {
	user: rawptr,
	text_width: proc(c: ^Canvas, value: string, size: f32, face := core.Typeface.UI) -> f32,
	line_height: proc(c: ^Canvas, size: f32, face := core.Typeface.UI) -> f32,
	measure_wrapped: proc(^Canvas, string, f32, f32, core.Typeface) -> core.Size,
	text: proc(c: ^Canvas, value: string, x, y, size: f32, color: theme.Color, width := f32(1e9), face := core.Typeface.UI),
	draw_wrapped: proc(^Canvas, string, core.Rect, f32, theme.Color, core.Typeface),
	fill: proc(^Canvas, core.Rect, theme.Color),
	// Optional continuous corners. A zero stroke fills the rectangle.
	continuous_rect: proc(^Canvas, core.Rect, f32, f32, theme.Color),
	fill_rounded: proc(^Canvas, core.Rect, f32, theme.Color),
	stroke_rect: proc(^Canvas, core.Rect, f32, theme.Color),
	set_clip: proc(^Canvas, core.Rect),
	clear_clip: proc(^Canvas),
	scale: f32,
	textarea_rows: proc(string, f32, f32, f32, core.Typeface) -> int,
	begin_paint: proc(^Canvas, ^core.Paint_Span, bool) -> bool,
	end_paint: proc(^Canvas, ^core.Paint_Span),
	begin_glass: proc(^Canvas, core.Rect, f32, theme.Color) -> bool,
	end_glass: proc(^Canvas),
}

// A successful read transfers a string allocated with context.allocator.
// A failed write must preserve the selection during a cut.
Services :: struct {
	user: rawptr,
	read_clipboard: proc(^Services) -> (string, bool),
	write_clipboard: proc(^Services, string) -> bool,
	set_text_input: proc(^Services, bool) -> bool,
	set_text_area: proc(^Services, core.Rect) -> bool,
}
