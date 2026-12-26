#+build !js
package application

import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(test)
unified_titlebar_reserves_native_space_and_tracks_resize :: proc(t: ^testing.T) {
	s: Session(int)
	init_session(&s, {}, {}, test_canvas(), {})
	defer destroy_session(&s)
	body := proc(_: int, ctx: ^Build_Context(int)) -> Widget(int) {
		return button(ctx, "Body", 1)
	}
	header := proc(_: int, ctx: ^Build_Context(int)) -> Widget(int) {
		return row(ctx, {button(ctx, "Back", 2), sized(text(ctx, "Workspace"), core.grow()), button(ctx, "Panel", 3)})
	}
	present := proc(_: Surface_Node(int)) -> bool { return false }
	draw_session(&s, 0, body, theme.LIGHT, {0,0,800,400}, present)
	testing.expect_value(t, s.frame.controls[0].bounds.y, f32(0))
	for size in ([4]core.Size{{800,78}, {440,72}, {1440,0}, {440,72}}) {
		draw_session(&s, 0, body, theme.LIGHT, {0,0,size.w,400}, present, header, {size.h,40})
		controls := s.frame.controls[:]
		testing.expect_value(t, len(controls), 3)
		left, right, content := controls[0], controls[1], controls[2]
		testing.expect_value(t, left.bounds.x, size.h)
		testing.expect_value(t, right.bounds.x + right.bounds.w, size.w)
		testing.expect(t, left.bounds.x + left.bounds.w <= right.bounds.x)
		testing.expect_value(t, content.bounds.y, f32(40))
		testing.expect(t, click(&s, left.id) && click(&s, right.id))
	}
}
