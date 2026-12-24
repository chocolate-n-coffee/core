#+build !js
package application

import "core:mem"
import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
test_context :: proc($M: typeid, arena: ^mem.Dynamic_Arena, canvas: ^Canvas,
	offsets: ^map[core.ID]Scroll_State, edits: ^map[core.ID]^Field_State, viewport: core.Rect) -> (Build_Context(M), Frame(M)) {
	allocator := mem.dynamic_arena_allocator(arena)
	return {allocator, viewport, theme.LIGHT, {}, nil}, {allocator = allocator, canvas = canvas, root_bounds = viewport,
		nodes = make([dynamic]^View_Node(M), allocator), controls = make([dynamic]core.Control, allocator),
		by_id = make(map[core.ID]^View_Node(M), allocator), scroll = offsets, edits = edits}
}

@(test)
keyed_widget_keeps_identity_when_siblings_move :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	var_scroll: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(var_scroll)
	defer destroy_fields(&edits)
	viewport := core.Rect{0, 0, 360, 120}
	ctx, frame := test_context(int, &arena, &canvas, &var_scroll, &edits, viewport)
	a := button(&ctx, "A", 1, key = 101)
	b := button(&ctx, "B", 2, key = 102)
	build_frame(&frame, &ctx, column(&ctx, {a, b}), {})
	wanted := frame.controls[1].id
	ctx, frame = test_context(int, &arena, &canvas, &var_scroll, &edits, viewport)
	build_frame(&frame, &ctx, column(&ctx, {b, a}), {})
	testing.expect_value(t, frame.controls[0].id, wanted)
	testing.expect_value(t, core.hit(frame.controls[:], 5, 5).id, wanted)
}

@(test)
modal_portal_routes_focus_and_input_to_the_panel :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	offsets: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	ctx, frame := test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 640, 480})
	open := button(&ctx, "Open", 1)
	close := button(&ctx, "Close", 2)
	content := column(&ctx, {open, dialog(&ctx, open, card(&ctx, {close}), true, 2)})
	build_frame(&frame, &ctx, content, {})
	testing.expect(t, frame.modal)
	testing.expect_value(t, len(frame.controls), 1)
	testing.expect_value(t, frame.controls[0].label, "Close")
	testing.expect_value(t, core.hit(frame.controls[:], 5, 5).id, 0)
}

@(test)
virtual_list_materializes_only_rows_in_the_viewport :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	offsets := make(map[core.ID]Scroll_State)
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	ctx, frame := test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 280, 100})
	widget := virtual_list(&ctx, 100_000, 20, proc(ctx: ^Build_Context(int), index: int, _: rawptr) -> Widget(int) {
		return button(ctx, "Row", index, key = core.ID(index + 1))
	}, key = 4)
	build_frame(&frame, &ctx, widget, {})
	testing.expect_value(t, len(frame.controls), 5)
	root := frame.nodes[0]
	testing.expect_value(t, root.layout.scroll_limit, 1_999_900)
	offsets[root.id] = {1040, 1}
	ctx, frame = test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 280, 100})
	build_frame(&frame, &ctx, widget, {})
	testing.expect_value(t, len(frame.controls), 5)
	first := frame.by_id[frame.controls[0].id]
	testing.expect_value(t, first.widget.on_press.? or_else -1, 52)
}

@(test)
calendar_uses_leap_year_and_sunday_start :: proc(t: ^testing.T) {
	testing.expect_value(t, calendar_weekday({2024, 2, 29}), 4)
	testing.expect_value(t, calendar_weekday({2026, 12, 6}), 0)
	testing.expect_value(t, calendar_adjacent({2026, 12, 7}, 1), Date{2027, 1, 1})
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	ctx := Build_Context(Date){allocator = mem.dynamic_arena_allocator(&arena), theme = theme.LIGHT}
	view := calendar(&ctx, {2024, 2, 1}, {2024, 2, 29}, proc(day: Date) -> Date { return day },
		proc(month: Date) -> Date { return month })
	count := 0
	for line in view.children[2:] {
		for entry in line.children {
			if entry.kind == .Button { count += 1 }
		}
	}
	testing.expect_value(t, count, 29)
}

@(private)
test_canvas :: proc() -> Canvas {
	return {
		text_width = proc(_: ^Canvas, value: string, size: f32, _: core.Typeface) -> f32 { return f32(len(value)) * size / 2 },
		line_height = proc(_: ^Canvas, size: f32, _: core.Typeface) -> f32 { return size },
	}
}
