#+build !js
package cnc_core

import "core:testing"

@(test)
layout_wraps_and_clips_scroll_content :: proc(t: ^testing.T) {
	label := Layout_Node{measure = proc(_: rawptr, width: f32) -> Size {
		return {160, 40 if width >= 0 && width < 160 else 20}
	}}
	row := Layout_Node{box = {width = grow(), height = fixed(60)}}
	content := Layout_Node{box = {flow = .Column, align = .Stretch, scroll = true, gap = 5,
		padding = inset(5)}, children = {&label, &row}, offset = 900}
	layout(&content, {10, 20, 110, 60})
	testing.expect_value(t, content.scroll_limit, 55)
	testing.expect_value(t, label.bounds, Rect{15, -30, 100, 40})
	testing.expect_value(t, label.clip.h, 0)
	testing.expect_value(t, row.clip, Rect{15, 20, 100, 55})
}

@(test)
layout_distributes_remaining_row_width :: proc(t: ^testing.T) {
	left := Layout_Node{box = {width = fixed(20), height = fixed(10)}}
	center := Layout_Node{box = {width = grow(1), height = fixed(10)}}
	right := Layout_Node{box = {width = grow(3), height = fixed(10)}}
	row := Layout_Node{box = {flow = .Row, gap = 4, align = .Center}, children = {&left, &center, &right}}
	layout(&row, {20, 10, 108, 30})
	testing.expect_value(t, left.bounds, Rect{20, 20, 20, 10})
	testing.expect_value(t, center.bounds, Rect{44, 20, 20, 10})
	testing.expect_value(t, right.bounds, Rect{68, 20, 60, 10})
}

@(test)
layout_redistributes_growth_after_a_child_reaches_its_maximum :: proc(t: ^testing.T) {
	left := Layout_Node{box = {width = grow(maximum = 25)}}
	center := Layout_Node{box = {width = grow(maximum = 40)}}
	right := Layout_Node{box = {width = grow()}}
	row := Layout_Node{box = {flow = .Row}, children = {&left, &center, &right}}
	layout(&row, {0, 0, 110, 60})
	testing.expect_value(t, left.bounds.w, 25)
	testing.expect_value(t, center.bounds.w, 40)
	testing.expect_value(t, right.bounds.w, 45)
}

@(test)
layout_measures_only_unfixed_dimensions :: proc(t: ^testing.T) {
	calls: [2]int
	child := Layout_Node{user = &calls, measure = proc(user: rawptr, width: f32) -> Size {
		counts := cast(^[2]int)user
		if width < 0 {
			counts[0] += 1
			return {100, 0}
		}
		counts[1] += 1
		return {0, 40 if width < 100 else 20}
	}}
	root := Layout_Node{children = {&child}}
	child.box.width = fixed(80)
	layout(&root, {0, 0, 200, 100})
	testing.expect_value(t, calls, [2]int{0, 1})
	testing.expect_value(t, child.bounds, Rect{0, 0, 80, 40})

	child.box.height = fixed(30)
	layout(&root, {0, 0, 200, 100})
	testing.expect_value(t, calls, [2]int{0, 1})
	testing.expect_value(t, child.bounds, Rect{0, 0, 80, 30})

	child.box.width = fit()
	layout(&root, {0, 0, 200, 100})
	testing.expect_value(t, calls, [2]int{1, 1})
	testing.expect_value(t, child.bounds, Rect{0, 0, 100, 30})
}

@(test)
moving_measured_panel_reuses_metrics_until_width_changes :: proc(t: ^testing.T) {
	calls: int
	root := Layout_Node{user = &calls, measure = proc(data: rawptr, width: f32) -> Size {
		(cast(^int)data)^ += 1
		return {200, 60 if width < 100 else 30}
	}}
	measure_layout(&root, 160)
	testing.expect_value(t, calls, 2)
	bounds := Rect{25, 12, 160, 30}
	place_measured(&root,bounds,bounds)
	testing.expect_value(t, calls, 2)
	testing.expect_value(t, root.bounds, bounds)
	place_measured(&root,{0,0,80,60},{0,0,80,60})
	testing.expect_value(t, calls, 4)
	testing.expect_value(t, root.preferred.h, f32(60))
}
