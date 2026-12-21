package cnc_app

import "core:testing"
import sdl "vendor:sdl3"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"
import ui "cnc:cnc_ui"

@(test)
desktop_canvas_preserves_public_widget_metrics :: proc(t: ^testing.T) {
	surface := sdl.CreateSurface(200, 80, .RGBA8888)
	if !testing.expect(t, surface != nil) { return }
	defer sdl.DestroySurface(surface)
	renderer := sdl.CreateSoftwareRenderer(surface)
	if !testing.expect(t, renderer != nil) { return }
	defer sdl.DestroyRenderer(renderer)
	backend: ui.Canvas
	if !testing.expect(t, ui.init_canvas(&backend, renderer, nil)) { return }
	defer ui.destroy_canvas(&backend)
	canvas := desktop_canvas()
	canvas.user = &backend
	ctx := Build_Context(int){allocator = context.allocator, theme = theme.LIGHT}
	label := text(&ctx, "Title", size = 17, face = .Secondary)
	defer delete(label.label)
	testing.expect_value(t, label.kind, Kind.Text)
	width := canvas->text_width(label.label, label.font_size, label.face)
	testing.expect(t, width > 0)
	testing.expect_value(t, width, ui.text_width(&backend, label.label, 17, core.Typeface.Secondary))
	testing.expect_value(t, canvas->line_height(17), ui.line_height(&backend, 17))
}
