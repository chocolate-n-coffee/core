package cnc_app

import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"
import ui "cnc:cnc_ui"

@(test)
desktop_canvas_preserves_public_widget_metrics :: proc(t: ^testing.T) {
	target: ui.Offscreen
	if !testing.expect(t, ui.init_offscreen(&target, 200, 80, nil)) { return }
	defer ui.destroy_offscreen(&target)
	canvas := ui.desktop_canvas()
	ui.bind_canvas(&canvas, &target.canvas)
	ctx := Build_Context(int){allocator = context.allocator, theme = theme.LIGHT}
	label := text(&ctx, "Title", size = 17, face = .Secondary)
	defer delete(label.label)
	testing.expect_value(t, label.kind, Kind.Text)
	width := canvas->text_width(label.label, label.font_size, label.face)
	testing.expect(t, width > 0)
	testing.expect_value(t, width, ui.text_width(&target.canvas, label.label, 17, core.Typeface.Secondary))
	testing.expect_value(t, canvas->line_height(17), ui.line_height(&target.canvas, 17))
}
