#+build !js
package cnc_core

import "core:testing"

ALL_SLOTS :: Slots{.Top, .Navigation, .Inspector, .Status}

scaffold :: proc(viewport: Rect, slots: Slots, preset: Preset, drawer: Drawer) -> Scaffold_Layout {
	return arrange_scaffold(viewport, {slots, preset, drawer, DEFAULT_SCAFFOLD})
}

@(test)
scaffold_presets_and_breakpoints :: proc(t: ^testing.T) {
	viewport := Rect{13, 23, 1000, 700}
	full := scaffold(viewport, ALL_SLOTS, .Full_Bars, .None)
	top := scaffold(viewport, ALL_SLOTS, .Sidebar_To_Top, .None)
	side := scaffold(viewport, ALL_SLOTS, .Full_Sidebar, .None)
	testing.expect(t, full.top.x == 13 && full.status.x == 13 && full.views[.Navigation].y == 75)
	testing.expect(t, top.top.x == 225 && top.status.x == 13 && top.views[.Navigation].y == 23)
	testing.expect(t, side.top.x == 225 && side.status.x == 225 && side.views[.Navigation].h == 700)
	for width in ([4]f32{659, 660, 903, 904}) {
		r := scaffold({13, 23, width, 700}, ALL_SLOTS, .Full_Bars, .None)
		testing.expect(t, (.Navigation in r.available) == (width < 660))
		testing.expect(t, (.Inspector in r.available) == (width < 904))
	}
	bare := scaffold(viewport, {}, .Full_Sidebar, .Inspector)
	testing.expect(t, bare.views[.Content] == viewport && bare.drawer == .None && bare.available == {})
	only_details := scaffold({0, 0, 700, 400}, {.Inspector}, .Full_Bars, .None)
	testing.expect(t, only_details.views[.Inspector].w == 244 && only_details.available == {})
}

@(test)
pointer_hit_and_button_guards :: proc(t: ^testing.T) {
	controls := [2]Control{
		button(1, "Open", {50, 10, 80, 30}),
		button(2, "Disabled", {140, 10, 80, 30}, true),
	}
	s: Interaction
	down := route(controls[:], s, {kind = .Down, x = 70, y = 22}).?
	s, _ = transition(s, down)
	testing.expect(t, s.pressed == 1 && s.focused == 1)
	up := route(controls[:], s, {kind = .Up, x = 70, y = 22}).?
	after, activated := transition(s, up)
	testing.expect(t, activated == 1 && after.pressed == 0)
	lost, _ := transition(s, {kind = .Leave})
	_, cancelled := transition(lost, up)
	testing.expect(t, cancelled == 0)
	disabled := route(controls[:], s, {kind = .Up, x = 155, y = 22}).?
	_, blocked := transition(s, disabled)
	testing.expect(t, disabled.disabled && blocked == 0)
}

fake_text :: proc(user: rawptr, label: string, size: f32, face: Typeface) -> Size {
	return {f32(len(label)) * size / 2, size}
}

@(test)
tabs_skip_disabled_and_use_injected_metrics :: proc(t: ^testing.T) {
	nodes: [dynamic]Control
	defer delete(nodes)
	items := [3]Tab_Item{{1, "Scene", false}, {2, "Disabled", true}, {3, "Notebook", false}}
	bounds := Rect{50, 20, 250, 70}
	tabs(&nodes, 10, 1, items[:], bounds, DEFAULT_METRICS.tab, {fake_text, nil})
	testing.expect(t, len(nodes) == 3 && nodes[0].selected && nodes[1].disabled)
	testing.expect(t, nodes[2].bounds.w > nodes[0].bounds.w)
	arrow := route(nodes[:], {focused = 1}, {kind = .Key, key = .Right}).?
	next, activation := transition({focused = 1}, arrow)
	testing.expect(t, activation == 3 && next.focused == 3)
	testing.expect(t, next_focus(nodes[:], 1, false) == 1)
}

@(test)
adapting_to_drawer_preserves_focus_preset_and_scroll :: proc(t: ^testing.T) {
	viewport := Rect{0, 0, 520, 380}
	before := Scene_State{focus_zone = .Navigation, preset = .Full_Sidebar, interaction = {focused = 90}}
	before.scroll[.Navigation] = 40
	nodes := [2]Control{button(NAV_TRIGGER, "Nav", {400, 10, 60, 30}), button(90, "Draft", {10, 90, 100, 30})}
	nodes[1].zone = .Navigation
	collapsed := scaffold(viewport, ALL_SLOTS, before.preset, .None)
	after := reconcile(before, collapsed, nodes[:1], {})
	testing.expect(t, after.interaction.focused == NAV_TRIGGER && after.remembered[.Navigation] == 90)
	testing.expect(t, after.scroll[.Navigation] == 40 && after.preset == .Full_Sidebar)
	event := Scene_Event{kind = .Widget, widget = {kind = .Activate, target = NAV_TRIGGER}}
	after, _ = scene_transition(after, event)
	opened := scaffold(viewport, ALL_SLOTS, before.preset, after.drawer)
	limits := [View]f32{.Navigation = 100, .Content = 0, .Inspector = 0}
	after = reconcile(after, opened, nodes[:], limits)
	testing.expect(t, after.drawer == .Navigation && after.interaction.focused == 90 && after.scroll[.Navigation] == 40)
	dismiss := route_scene(after, opened, nodes[:], limits, {kind = .Down, x = 490, y = 230}).?
	after, _ = scene_transition(after, dismiss)
	testing.expect(t, after.drawer == .None && after.interaction.focused == NAV_TRIGGER && after.preset == .Full_Sidebar)
}
