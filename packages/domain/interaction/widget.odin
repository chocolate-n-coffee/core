package interaction

import "core:math"
import geometry "../layout"

ID :: distinct u64
Typeface :: enum { UI, Secondary, Mono, Bold, Mono_Bold }
Role :: enum { Button, Tab, Checkbox, Switch, Radio, Slider, Text_Field, Menu_Item, Divider }
Zone :: enum { Chrome, Navigation, Content, Inspector }

Text_Measure_Proc :: #type proc(user: rawptr, label: string, size: f32, face: Typeface) -> geometry.Size
Text_Measurer :: struct { measure: Text_Measure_Proc, user: rawptr }
Button_Metrics :: struct { padding_x, padding_y, min_height, font_size: f32 }
Tab_Metrics :: struct { padding_x, padding_y, min_height, gap, font_size: f32 }
Style_Metrics :: struct {
	scaffold: geometry.Scaffold_Metrics,
	button: Button_Metrics,
	tab: Tab_Metrics,
}

DEFAULT_METRICS :: Style_Metrics{
	scaffold = geometry.DEFAULT_SCAFFOLD,
	button = {10, 5, 30, 14},
	tab = {12, 9, 42, 2, 15},
}

Control :: struct {
	id, group: ID,
	role: Role,
	zone: Zone,
	bounds, clip: geometry.Rect,
	label: string,
	disabled, selected: bool,
}

measure_text :: proc(measurer: Text_Measurer, label: string, size: f32, face := Typeface.UI) -> geometry.Size {
	if measurer.measure == nil { return {0, size} }
	return measurer.measure(measurer.user, label, size, face)
}

button_size :: proc(metrics: Button_Metrics, measurer: Text_Measurer, label: string) -> geometry.Size {
	text := measure_text(measurer, label, metrics.font_size)
	return {math.ceil(text.w + 2 * metrics.padding_x),
		math.ceil(max(metrics.min_height, text.h + 2 * metrics.padding_y))}
}

button :: proc(id: ID, label: string, bounds: geometry.Rect, disabled := false, selected := false) -> Control {
	return {id = id, role = .Button, bounds = bounds, clip = bounds,
		label = label, disabled = disabled, selected = selected}
}

Tab_Item :: struct { id: ID, label: string, disabled: bool }

tabs :: proc(controls: ^[dynamic]Control, group, selection: ID, items: []Tab_Item,
	bounds: geometry.Rect, metrics: Tab_Metrics, measurer: Text_Measurer) {
	if len(items) == 0 { return }
	n := f32(len(items))
	gap := clamp(metrics.gap, 0, max(0, bounds.w / n))
	available := max(0, bounds.w - (n - 1) * gap)
	total, height: f32
	for item in items {
		size := measure_text(measurer, item.label, metrics.font_size)
		total += max(1, size.w + 2 * metrics.padding_x)
		height = max(height, size.h + 2 * metrics.padding_y)
	}
	height = min(bounds.h, max(metrics.min_height, height))
	x := bounds.x
	for item in items {
		size := measure_text(measurer, item.label, metrics.font_size)
		ideal := max(1, size.w + 2 * metrics.padding_x)
		width := ideal + (available - total) / n if available >= total else ideal * available / total
		r := geometry.Rect{x, bounds.y, width, height}
		append(controls, Control{id = item.id, group = group, role = .Tab, bounds = r,
			clip = bounds, label = item.label, selected = item.id == selection, disabled = item.disabled})
		x += width + gap
	}
}

Input_Kind :: enum { Move, Down, Up, Leave, Wheel, Key }
Key :: enum {
	None, Tab, Enter, Space, Escape, Left, Right, Home, End, Page_Up, Page_Down, One, Two, Three,
	Up, Down, Backspace, Delete, A, C, V, X, Z,
}
Input :: struct {
	kind: Input_Kind,
	x, y, wheel: f32,
	key: Key,
	shift, repeat: bool,
}

Interaction :: struct { hovered, pressed, focused: ID, focus_visible: bool }
Widget_Event_Kind :: enum { Hover, Press, Release, Focus, Activate, Leave, Cancel }
Widget_Event :: struct {
	kind: Widget_Event_Kind,
	target: ID,
	disabled: bool,
}

find_control :: proc(controls: []Control, id: ID) -> (Control, bool) {
	if id != 0 {
		for control in controls {
			if control.id == id { return control, true }
		}
	}
	return {}, false
}

lookup :: proc(controls: []Control, id: ID) -> (Control, bool) {
	control, found := find_control(controls, id)
	return control, found && control.clip.w > 0 && control.clip.h > 0
}

hit :: proc(controls: []Control, x, y: f32) -> Control {
	for i := len(controls) - 1; i >= 0; i -= 1 {
		control := controls[i]
		if geometry.contains(control.clip, x, y) && geometry.contains(control.bounds, x, y) { return control }
	}
	return {}
}

route :: proc(controls: []Control, state: Interaction, input: Input) -> Maybe(Widget_Event) {
	switch input.kind {
	case .Move, .Down, .Up:
		target := hit(controls, input.x, input.y)
		kind := Widget_Event_Kind.Hover
		if input.kind == .Down { kind = .Press }
		if input.kind == .Up { kind = .Release }
		if kind == .Hover && state.hovered == (0 if target.disabled else target.id) { return nil }
		return Widget_Event{kind, target.id, target.disabled}
	case .Leave: return Widget_Event{kind = .Leave}
	case .Wheel: return nil
	case .Key:
		focused, _ := lookup(controls, state.focused)
		#partial switch input.key {
		case .Tab:
			if id := next_focus(controls, state.focused, input.shift); id != 0 {
				return Widget_Event{kind = .Focus, target = id}
			}
		case .Enter, .Space:
			if focused.id != 0 && !input.repeat {
				return Widget_Event{.Activate, focused.id, focused.disabled}
			}
		case .Left, .Right, .Up, .Down, .Home, .End:
			if grouped(focused.role) && focused.id != 0 {
				id := next_tab(controls, focused, input.key)
				if id != 0 { return Widget_Event{kind = .Activate, target = id} }
			}
		}
	}
	return nil
}

transition :: proc(before: Interaction, event: Widget_Event) -> (Interaction, ID) {
	after := before
	id := ID(0) if event.disabled else event.target
	activated: ID
	switch event.kind {
	case .Hover: after.hovered = id
	case .Press:
		after.hovered = id
		after.pressed = id
		after.focus_visible = false
		if id != 0 { after.focused = id }
	case .Release:
		if id != 0 && before.pressed == id { activated = id }
		after.hovered = id
		after.pressed = 0
	case .Focus: after.focused, after.focus_visible = id, id != 0
	case .Activate:
		if id != 0 {
			after.focused, after.focus_visible = id, true
			activated = id
		}
	case .Leave:
		after.hovered = 0
		after.pressed = 0
	case .Cancel:
		after.hovered = 0
		after.pressed = 0
	}
	return after, activated
}

focusable :: proc(control: Control) -> bool {
	return control.id != 0 && !control.disabled && control.clip.w > 0 && control.clip.h > 0
}

grouped :: proc(role: Role) -> bool { return role == .Tab || role == .Radio || role == .Menu_Item }

tab_stop :: proc(controls: []Control, control: Control) -> bool {
	if !focusable(control) { return false }
	if !grouped(control.role) || control.selected { return true }
	first: ID
	for item in controls {
		if item.role != control.role || item.group != control.group || !focusable(item) { continue }
		if item.selected { return false }
		if first == 0 { first = item.id }
	}
	return control.id == first
}

next_focus :: proc(controls: []Control, from: ID, reverse: bool) -> ID {
	if len(controls) == 0 { return 0 }
	step := -1 if reverse else 1
	index := 0 if reverse else len(controls) - 1
	for control, i in controls {
		if control.id == from {
			index = i
			break
		}
	}
	for _ in controls {
		index = (index + step + len(controls)) % len(controls)
		if tab_stop(controls, controls[index]) { return controls[index].id }
	}
	return 0
}

next_tab :: proc(controls: []Control, from: Control, key: Key) -> ID {
	if len(controls) == 0 { return 0 }
	step := -1 if key == .Left || key == .Up || key == .End else 1
	index := 0 if key == .End else len(controls) - 1
	if key == .Left || key == .Right || key == .Up || key == .Down {
		for item, i in controls {
			if item.id == from.id { index = i; break }
		}
	}
	for _ in controls {
		index = (index + step + len(controls)) % len(controls)
		item := controls[index]
		if item.role == from.role && item.group == from.group && focusable(item) { return item.id }
	}
	return 0
}
