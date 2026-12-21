package cnc_style

import core "cnc:cnc_core"
import ui "cnc:cnc_ui"

Bar :: struct {
	controls: proc(user: rawptr, out: ^[dynamic]core.Control, bounds: core.Rect,
		metrics: core.Style_Metrics, measurer: core.Text_Measurer),
	draw: proc(user: rawptr, canvas: ^ui.Canvas, bounds: core.Rect),
}

Scaffold_Content :: struct {
	title, status: string,
	slots: core.Slots,
	user: rawptr,
	top_bar, status_bar: Bar,
	measure: proc(user: rawptr, canvas: ^ui.Canvas, view: core.View, width: f32) -> f32,
	controls: proc(user: rawptr, out: ^[dynamic]core.Control, view: core.View,
		bounds: core.Rect, metrics: core.Style_Metrics, measurer: core.Text_Measurer),
	draw: proc(user: rawptr, canvas: ^ui.Canvas, view: core.View, bounds: core.Rect),
}

Frame :: struct {
	layout: core.Scaffold_Layout,
	nodes: [dynamic]core.Control,
	content: [core.View]core.Rect,
	limits: [core.View]f32,
	viewport: core.Rect,
	title_bound: core.Rect,
}

destroy_frame :: proc(frame: ^Frame) {
	delete(frame.nodes)
	frame.nodes = nil
}

PRESET_LABELS := [core.Preset]string{
	.Full_Bars = "Full bars", .Sidebar_To_Top = "Sidebar top", .Full_Sidebar = "Full sidebar",
}
NARROW_LABELS := [core.Preset]string{
	.Full_Bars = "Bars", .Sidebar_To_Top = "Top", .Full_Sidebar = "Full",
}

// Arrange consumes the snapshot and builds the sole source of hit rectangles.
// A resize can yield a new canonical focus or scroll state for the actor.
arrange :: proc(frame: ^Frame, canvas: ^ui.Canvas, viewport: core.Rect, snapshot: core.Scene_State,
	style: ^Style, content: Scaffold_Content) -> core.Scene_State {
	frame.viewport = viewport
	frame.layout = core.arrange_scaffold(viewport, {content.slots, snapshot.preset, snapshot.drawer, style.metrics.scaffold})
	frame.limits = {}
	frame.content = {}
	clear(&frame.nodes)
	measurer := text_measurer(canvas)
	if .Top in content.slots {
		arrange_toolbar(frame, snapshot, style.metrics, measurer, content.slots)
		arrange_bar(frame, content.top_bar, content.user, frame.title_bound, style.metrics, measurer)
	}
	for rect, view in frame.layout.views {
		if rect.w <= 0 || rect.h <= 0 { continue }
		height := rect.h
		if content.measure != nil { height = max(height, content.measure(content.user, canvas, view, rect.w)) }
		frame.limits[view] = height - rect.h
		region := core.Rect{rect.x, rect.y - clamp(snapshot.scroll[view], 0, frame.limits[view]), rect.w, height}
		frame.content[view] = region
		if content.controls == nil { continue }
		if frame.layout.drawer != .None && view != core.drawer_view(frame.layout.drawer) { continue }
		first := len(frame.nodes)
		content.controls(content.user, &frame.nodes, view, region, style.metrics, measurer)
		for &node in frame.nodes[first:] {
			node.zone = core.view_zone(view)
			node.clip = core.intersect(core.intersect(node.clip, node.bounds), rect)
		}
	}
	if !(.Top in content.slots) { arrange_toolbar(frame, snapshot, style.metrics, measurer, content.slots) }
	arrange_bar(frame, content.status_bar, content.user, frame.layout.status, style.metrics, measurer)
	return core.reconcile(snapshot, frame.layout, frame.nodes[:], frame.limits)
}

arrange_bar :: proc(frame: ^Frame, bar: Bar, user: rawptr, bounds: core.Rect,
	metrics: core.Style_Metrics, measurer: core.Text_Measurer) {
	if bar.controls == nil || bounds.w <= 0 || bounds.h <= 0 { return }
	first := len(frame.nodes)
	bar.controls(user, &frame.nodes, bounds, metrics, measurer)
	for &node in frame.nodes[first:] {
		node.zone = .Chrome
		node.clip = core.intersect(core.intersect(node.clip, node.bounds), bounds)
	}
}

arrange_toolbar :: proc(frame: ^Frame, snapshot: core.Scene_State, metrics: core.Style_Metrics,
	measurer: core.Text_Measurer, slots: core.Slots) {
	bar := frame.layout.top
	if bar.h == 0 {
		// A Scaffold can omit its top slot while still having reachable drawers.
		bar = frame.layout.views[.Content]
		bar.h = min(bar.h, metrics.button.min_height + 12)
	}
	end := bar.x + bar.w - 10
	top := bar.y + 5
	for drawer in ([2]core.Drawer{.Inspector, .Navigation}) {
		if !(drawer in frame.layout.available) { continue }
		label := "Nav" if drawer == .Navigation else "Details"
		end = toolbar_button(frame, bar, end, top, core.trigger(drawer), label,
			drawer == frame.layout.drawer, metrics.button, measurer)
	}
	if .Top in slots && .Navigation in slots {
		labels := NARROW_LABELS if end - bar.x < 345 else PRESET_LABELS
		for preset in ([3]core.Preset{.Full_Sidebar, .Sidebar_To_Top, .Full_Bars}) {
			end = toolbar_button(frame, bar, end, top, core.PRESET_FIRST + core.ID(preset), labels[preset],
				preset == snapshot.preset, metrics.button, measurer)
		}
	}
	frame.title_bound = {bar.x + 14, bar.y, max(0, end - bar.x - 22), bar.h}
}

toolbar_button :: proc(frame: ^Frame, bar: core.Rect, right, top: f32, id: core.ID, label: string,
	selected: bool, metrics: core.Button_Metrics, measurer: core.Text_Measurer) -> f32 {
	size := core.button_size(metrics, measurer, label)
	h := min(size.h, max(0, bar.h - 10))
	r := core.Rect{right - size.w, max(top, bar.y + (bar.h - h) / 2), size.w, h}
	node := core.button(id, label, r, selected = selected)
	node.clip = core.intersect(bar, r)
	append(&frame.nodes, node)
	return r.x - 4
}

input :: proc(frame: ^Frame, state: core.Scene_State, event: core.Input) -> Maybe(core.Scene_Event) {
	return core.route_scene(state, frame.layout, frame.nodes[:], frame.limits, event)
}

paint :: proc(frame: ^Frame, canvas: ^ui.Canvas, snapshot: core.Scene_State,
	style: ^Style, content: Scaffold_Content) {
	p := style.palette
	ui.fill(canvas, frame.viewport, p.surface)
	for view in ([3]core.View{.Content, .Navigation, .Inspector}) {
		if frame.layout.drawer != .None && view == core.drawer_view(frame.layout.drawer) { continue }
		paint_panel(frame, canvas, snapshot, style, content, view)
	}
	if frame.layout.drawer != .None {
		ui.fill(canvas, frame.layout.views[.Content], p.shade)
		paint_panel(frame, canvas, snapshot, style, content, core.drawer_view(frame.layout.drawer))
	}
	top := frame.layout.top
	if top.h > 0 {
		ui.fill(canvas, top, p.surface)
		ui.fill(canvas, {top.x, top.y + top.h - 1, top.w, 1}, p.border)
		paint_bar(canvas, content.top_bar, content.user, frame.title_bound, content.title, 18, p.ink)
	}
	status := frame.layout.status
	if status.h > 0 {
		ui.fill(canvas, status, p.surface)
		ui.fill(canvas, {status.x, status.y, status.w, 1}, p.border)
		paint_bar(canvas, content.status_bar, content.user, {status.x + 14, status.y, status.w - 28, status.h},
			content.status, 13, p.muted)
	}
	for node in frame.nodes {
		if node.zone == .Chrome { paint_control(canvas, node, snapshot.interaction, style) }
	}
}

paint_bar :: proc(canvas: ^ui.Canvas, bar: Bar, user: rawptr, bounds: core.Rect,
	label: string, font_size: f32, color: ui.Color) {
	if bounds.w <= 0 || bounds.h <= 0 { return }
	if bar.draw != nil {
		ui.set_clip(canvas, bounds)
		bar.draw(user, canvas, bounds)
		ui.clear_clip(canvas)
	} else {
		ui.text(canvas, label, bounds.x, bounds.y + (bounds.h - ui.line_height(canvas, font_size)) / 2,
			font_size, color, bounds.w)
	}
}

paint_panel :: proc(frame: ^Frame, canvas: ^ui.Canvas, snapshot: core.Scene_State, style: ^Style,
	content: Scaffold_Content, view: core.View) {
	viewport := frame.layout.views[view]
	if viewport.w <= 0 || viewport.h <= 0 { return }
	p := style.palette
	background := p.surface
	if view == .Content { background = p.work_area }
	if view == .Navigation { background = p.sidebar }
	ui.fill(canvas, viewport, background)
	if content.draw != nil {
		ui.set_clip(canvas, viewport)
		content.draw(content.user, canvas, view, frame.content[view])
		ui.clear_clip(canvas)
	}
	for node in frame.nodes {
		if node.zone == core.view_zone(view) { paint_control(canvas, node, snapshot.interaction, style) }
	}
	if limit := frame.limits[view]; limit > 0 {
		thumb := min(viewport.h, max(24, viewport.h * viewport.h / (viewport.h + limit)))
		y := viewport.y + (viewport.h - thumb) * snapshot.scroll[view] / limit
		color := p.muted
		color.a = 120
		ui.fill(canvas, {viewport.x + viewport.w - 6, y, 3, thumb}, color)
	}
	if view == .Navigation {
		ui.fill(canvas, {viewport.x + viewport.w - 1, viewport.y, 1, viewport.h}, p.border)
	} else if view == .Inspector {
		ui.fill(canvas, {viewport.x, viewport.y, 1, viewport.h}, p.border)
	}
}
