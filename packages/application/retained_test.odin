#+build !js
package application

import "core:mem"
import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
retained_button :: proc(value: int, ctx: ^Build_Context(int)) -> Widget(int) {
	return column(ctx, {button(ctx, "Item", value)})
}

@(test)
retained_dependencies_and_lifetime :: proc(t: ^testing.T) {
	session: Session(int)
	init_session(&session, {}, {}, test_canvas(), {})
	defer destroy_session(&session)
	scene := &session.retained
	ctx := Build_Context(int){mem.dynamic_arena_allocator(&session.arena), {0,0,320,200}, theme.LIGHT, {}, scene}
	deps := [2]u64{1,2}
	first := retained(&ctx, 10, deps[:], 1, retained_button)
	second := retained(&ctx, 10, {3}, 2, retained_button)
	testing.expect_value(t, first.children[0].on_press.? or_else -1, 1)
	testing.expect_value(t, second.children[0].on_press.? or_else -1, 2)
	sweep_scene(scene)
	mem.dynamic_arena_reset(&session.arena)
	ctx.clock.now_ms += 20
	hit := retained(&ctx, 10, deps[:], 1, retained_button)
	testing.expect(t, scene.hits == 1 && hit.children[0].label == "Item")
	sweep_scene(scene)
	deps[1] += 1
	changed := retained(&ctx, 10, deps[:], 3, retained_button)
	testing.expect_value(t, changed.children[0].on_press.? or_else -1, 3)
	sweep_scene(scene)
	for i in 0..<4 {
		switch i {
		case 0: ctx.theme = theme.DARK
		case 1: ctx.viewport.w += 10
		case 2: ctx.clock.reduced_motion = true
		case 3: deps[0] += 1
		}
		_ = retained(&ctx, 10, deps[:], 3, retained_button)
		testing.expect_value(t, scene.misses, 1)
		sweep_scene(scene)
	}
	for i in 1..=32 { _ = retained(&ctx, core.ID(i), nil, i, retained_button) }
	sweep_scene(scene)
	testing.expect_value(t, len(scene.entries), 32)
	sweep_scene(scene)
	testing.expect_value(t, len(scene.entries), 0)
}

@(private)
scrolling_panel :: proc(_: int, c: ^Build_Context(int)) -> Widget(int) {
	body := column(c, {
		sized(button(c, "First", 1), core.grow(), core.fixed(70)),
		sized(button(c, "Second", 2), core.grow(), core.fixed(70)),
	}, align = .Stretch)
	return column(c, {scroll_view(c, body, key = 70)}, align = .Stretch)
}

@(test)
retained_layout_matches_fresh_controls :: proc(t: ^testing.T) {
	session: Session(int)
	init_session(&session, {}, {}, test_canvas(), {})
	defer destroy_session(&session)
	for step in 0..<7 {
		mem.dynamic_arena_reset(&session.arena)
		if step == 4 { session.canvas.scale = 2 }
		ctx, frame := test_context(int, &session.arena, &session.canvas, &session.scroll, &session.edits, {0,0,320,80})
		ctx.scene = &session.retained
		frame.sequence = u64(step + 1)
		panel := retained(&ctx, 2, nil, 0, scrolling_panel)
		if step >= 5 { panel = theme_scope(panel, theme.DARK) }
		pad: f32 = 20 if step >= 3 else 0
		build_frame(&frame, &ctx, padding(&ctx, pad, panel), {})
		if step == 1 || step == 6 {
			testing.expect_value(t, frame.layout_reused, 4)
		} else {
			testing.expect_value(t, frame.layout_reused, 0)
		}
		_, fresh := test_context(int, &session.arena, &session.canvas, &session.scroll, &session.edits, ctx.viewport)
		panel.retention = nil
		build_frame(&fresh, &ctx, padding(&ctx, pad, panel), {})
		for node, i in frame.nodes {
			testing.expect_value(t, node.layout.bounds, fresh.nodes[i].layout.bounds)
			testing.expect_value(t, node.layout.clip, fresh.nodes[i].layout.clip)
			testing.expect_value(t, node.layout.preferred, fresh.nodes[i].layout.preferred)
		}
		if step == 1 { testing.expect(t, scroll_at(&frame, &session.scroll, {kind=.Wheel,x=5,y=5,wheel=60})) }
		if step == 2 { testing.expect_value(t, core.hit(frame.controls[:], 5, 20).id, frame.controls[1].id) }
		sweep_scene(ctx.scene)
	}
}
