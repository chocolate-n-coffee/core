package navigation

import geometry "../layout"
import widgets "../interaction"

PRESET_FIRST :: widgets.ID(0xffff_ffff_ffff_ff00)
NAV_TRIGGER :: widgets.ID(0xffff_ffff_ffff_ff10)
INSPECTOR_TRIGGER :: widgets.ID(0xffff_ffff_ffff_ff11)

Scene_State :: struct {
	interaction: widgets.Interaction,
	focus_zone: widgets.Zone,
	preset: geometry.Preset,
	drawer, restore: geometry.Drawer,
	remembered: [geometry.Drawer]widgets.ID,
	scroll: [geometry.View]f32,
}

Scene_Event_Kind :: enum { Widget, Preset, Close_Drawer, Scroll, Reflow }
Scene_Event :: struct {
	kind: Scene_Event_Kind,
	widget: widgets.Widget_Event,
	zone: widgets.Zone,
	preset: geometry.Preset,
	view: geometry.View,
	scroll: f32,
	reflow: Scene_State,
}

view_zone :: proc(view: geometry.View) -> widgets.Zone {
	switch view {
	case .Navigation: return .Navigation
	case .Inspector: return .Inspector
	case .Content: return .Content
	}
	return .Content
}

zone_drawer :: proc(zone: widgets.Zone) -> geometry.Drawer {
	switch zone {
	case .Navigation: return .Navigation
	case .Inspector: return .Inspector
	case .Chrome, .Content: return .None
	}
	return .None
}

trigger :: proc(drawer: geometry.Drawer) -> widgets.ID {
	return NAV_TRIGGER if drawer == .Navigation else INSPECTOR_TRIGGER
}

close_drawer :: proc(state: ^Scene_State) {
	drawer := state.drawer
	if drawer == .None { return }
	if zone_drawer(state.focus_zone) == drawer {
		state.remembered[drawer] = state.interaction.focused
	}
	state.drawer = .None
	state.restore = .None
	state.interaction = {focused = trigger(drawer)}
	state.focus_zone = .Chrome
}

scene_transition :: proc(before: Scene_State, event: Scene_Event) -> (Scene_State, widgets.ID) {
	after := before
	activation: widgets.ID
	switch event.kind {
	case .Reflow: return event.reflow, 0
	case .Preset: after.preset = event.preset
	case .Close_Drawer: close_drawer(&after)
	case .Scroll: after.scroll[event.view] = event.scroll
	case .Widget:
		after.interaction, activation = widgets.transition(before.interaction, event.widget)
		if after.interaction.focused != before.interaction.focused { after.focus_zone = event.zone }
		if activation >= PRESET_FIRST && activation < PRESET_FIRST + 3 {
			after.preset = geometry.Preset(activation - PRESET_FIRST)
			activation = 0
		}
		if activation == NAV_TRIGGER || activation == INSPECTOR_TRIGGER {
			target := geometry.Drawer.Navigation if activation == NAV_TRIGGER else geometry.Drawer.Inspector
			if target == before.drawer {
				close_drawer(&after)
			} else {
				if before.drawer != .None && zone_drawer(before.focus_zone) == before.drawer {
					after.remembered[before.drawer] = before.interaction.focused
				}
				after.drawer, after.restore = target, target
			}
			activation = 0
		}
	}
	return after, activation
}

reconcile :: proc(before: Scene_State, layout: geometry.Scaffold_Layout, controls: []widgets.Control, limits: [geometry.View]f32) -> Scene_State {
	after := before
	after.drawer = layout.drawer
	for view in geometry.View {
		if layout.views[view].h > 0 {
			after.scroll[view] = clamp(before.scroll[view], 0, limits[view])
		}
	}
	if before.restore != .None {
		drawer := before.restore
		zone := view_zone(geometry.drawer_view(drawer))
		wanted := before.remembered[drawer]
		if item, found := widgets.lookup(controls, wanted); found && widgets.focusable(item) {
			after.interaction.focused = wanted
			after.focus_zone = zone
		} else {
			for item in controls {
				if item.zone == zone && widgets.tab_stop(controls, item) {
					after.interaction.focused = item.id
					after.focus_zone = zone
					break
				}
			}
		}
		after.restore = .None
	}
	if focus, found := widgets.find_control(controls, after.interaction.focused); !found || focus.disabled {
		drawer := zone_drawer(before.focus_zone)
		if drawer != .None && drawer in layout.available {
			after.remembered[drawer] = before.interaction.focused
			after.interaction.focused = trigger(drawer)
			after.focus_zone = .Chrome
		} else {
			after.interaction.focused = 0
		}
		for candidate in ([2]geometry.Drawer{.Navigation, .Inspector}) {
			if before.interaction.focused == trigger(candidate) && !(candidate in layout.available) {
				if item, visible := widgets.lookup(controls, before.remembered[candidate]); visible && !item.disabled {
					after.interaction.focused = item.id
					after.focus_zone = item.zone
				}
			}
		}
	}
	if _, found := widgets.lookup(controls, before.interaction.pressed); !found { after.interaction.pressed = 0 }
	if _, found := widgets.lookup(controls, before.interaction.hovered); !found { after.interaction.hovered = 0 }
	return after
}

route_scene :: proc(state: Scene_State, layout: geometry.Scaffold_Layout, controls: []widgets.Control,
	limits: [geometry.View]f32, input: widgets.Input) -> Maybe(Scene_Event) {
	if input.kind == .Key {
		#partial switch input.key {
		case .One, .Two, .Three:
			return Scene_Event{kind = .Preset, preset = geometry.Preset(int(input.key) - int(widgets.Key.One))}
		case .Escape:
			if state.drawer != .None { return Scene_Event{kind = .Close_Drawer} }
		case .Home, .End, .Page_Up, .Page_Down:
			if focus, found := widgets.lookup(controls, state.interaction.focused); found && widgets.grouped(focus.role) {
				if input.key == .Home || input.key == .End {
					if event, accepted := widgets.route(controls, state.interaction, input).?; accepted {
						return Scene_Event{kind = .Widget, widget = event, zone = focus.zone}
					}
				}
			}
			view := .Content if state.drawer == .None else geometry.drawer_view(state.drawer)
			scroll := state.scroll[view]
			page := max(0, layout.views[view].h - 24)
			#partial switch input.key {
			case .Home: scroll = 0
			case .End: scroll = limits[view]
			case .Page_Up: scroll -= page
			case .Page_Down: scroll += page
			}
			return Scene_Event{kind = .Scroll, view = view, scroll = clamp(scroll, 0, limits[view])}
		}
	}
	if input.kind == .Wheel {
		for rect, view in layout.views {
			if state.drawer != .None && view != geometry.drawer_view(state.drawer) { continue }
			if geometry.contains(rect, input.x, input.y) {
				return Scene_Event{kind = .Scroll, view = view,
					scroll = clamp(state.scroll[view] + input.wheel, 0, limits[view])}
			}
		}
		return nil
	}
	if state.drawer != .None && input.kind == .Down &&
	   !geometry.contains(layout.views[geometry.drawer_view(state.drawer)], input.x, input.y) &&
	   widgets.hit(controls, input.x, input.y).id == 0 {
		return Scene_Event{kind = .Close_Drawer}
	}
	if event, accepted := widgets.route(controls, state.interaction, input).?; accepted {
		control, _ := widgets.lookup(controls, event.target)
		return Scene_Event{kind = .Widget, widget = event, zone = control.zone}
	}
	return nil
}
