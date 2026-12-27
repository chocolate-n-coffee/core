package application

import "core:strings"
import "core:fmt"
import "core:unicode/utf8"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"

@(private)
Field_State :: struct {
	edit: core.Text_Edit,
	lines: [dynamic]int,
	history: core.Document,
	frame: u64,
	shift_x, shift_y: f32,
}

@(private)
field_for :: proc(fields: ^map[core.ID]^Field_State, id: core.ID, value: string, multiline: bool,
	frame: u64) -> ^Field_State {
	mode := core.Text_Edit_Mode.Multi_Line if multiline else .Single_Line
	if fields^ == nil { fields^ = make(map[core.ID]^Field_State) }
	field := fields^[id]
	if field == nil {
		field = new(Field_State)
		fields^[id] = field
	}
	if mode != field.edit.mode || value != core.text_edit_text(&field.edit) {
		_ = core.text_edit_init(&field.edit, value, mode)
		core.document_destroy(&field.history)
		reindex(field,0)
	}
	field.frame = frame
	return field
}

@(private)
release_field :: proc(fields: ^map[core.ID]^Field_State, id: core.ID) {
	if field, exists := fields^[id]; exists {
		core.document_destroy(&field.history)
		delete(field.lines)
		core.text_edit_destroy(&field.edit)
		free(field)
		delete_key(fields, id)
	}
}

@(private)
destroy_fields :: proc(fields: ^map[core.ID]^Field_State) {
	for _, field in fields^ {
		core.document_destroy(&field.history)
		delete(field.lines)
		core.text_edit_destroy(&field.edit)
		free(field)
	}
	delete(fields^)
}

@(private)
sync_field_focus :: proc(session: ^Session($M)) {
	focus := session.navigation.scene.interaction.focused
	node := session.frame.by_id[focus]
	if node == nil || node.edit == nil || node.widget.disabled { focus = 0 }
	if session.input_field != focus {
		if previous := session.edits[session.input_field]; previous != nil {
			core.text_edit_clear_composition(&previous.edit)
		}
		session.input_field = 0
		if session.services->set_text_input(focus != 0) { session.input_field = focus }
	}
	if focus != 0 {
		caret := field_caret(node)
		_ = session.services->set_text_area({caret.x, caret.y, 1, caret.h})
	}
}

dragging_divider :: proc(session: ^Session($M)) -> bool {
	node := session.frame.by_id[session.drag_slider]
	return session.drag_slider != 0 && node != nil && node.widget.kind == .Divider && node.widget.on_value != nil
}

native_session :: proc(session: ^Session($M), event: core.Native_Event) -> bool {
	if sidebar_native(session,event) { return true }
	ref := session.ref
	frame := &session.frame
	node := frame.by_id[session.navigation.scene.interaction.focused]
	#partial switch event.kind {
	case .Focus_Lost:
		session.drag_slider = 0
		if node != nil && node.edit != nil { core.text_edit_clear_composition(&node.edit.edit) }
		_ = input_session(session, {kind = .Leave})
		return true
	case .Pointer_Down:
		target := core.hit(frame.controls[:], event.x, event.y)
		hit := frame.by_id[target.id]
		if hit == nil || target.disabled { return false }
		if event.button == .Right {
			if message, menu := hit.widget.on_context.?; menu { return state.send(ref, message) }
			return false
		}
		if event.button != .Left { return false }
		if hit.edit != nil || hit.widget.kind == .Slider || hit.widget.kind == .Divider {
			_ = input_session(session, {kind = .Down, x = event.x, y = event.y})
			if hit.edit != nil {
				cursor := field_offset(hit, event.x, event.y)
				anchor := hit.edit.edit.anchor if .Shift in event.modifiers else cursor
				core.text_edit_set_selection(&hit.edit.edit, anchor, cursor)
			} else {
				session.drag_slider, session.drag_x = hit.id, event.x
				_ = slider_at(ref, hit, event.x)
			}
			return true
		}
	case .Pointer_Move:
		if .Left not_in event.buttons { return false }
		if slider := frame.by_id[session.drag_slider]; slider != nil {
			session.drag_x = event.x
			return slider_at(ref, slider, event.x)
		}
		if node != nil && node.edit != nil && session.navigation.scene.interaction.pressed == node.id {
			core.text_edit_set_selection(&node.edit.edit, node.edit.edit.anchor, field_offset(node, event.x, event.y))
			return true
		}
	case .Pointer_Up:
		if event.button == .Left {
			// A release can be the last position sampled for this frame.
			// Still let legacy input clear the pressed control below.
			if event.x != session.drag_x && dragging_divider(session) {
				_ = slider_at(ref, frame.by_id[session.drag_slider], event.x)
			}
			session.drag_slider = 0
		}
	case .Key_Down:
		if _, popup := frame.popup_dismiss.?; popup && event.key == .Down && node != nil && node.edit != nil {
			options := frame.controls[frame.popup_first_control:]
			if next := core.next_focus(options, 0, false); next != 0 {
				session.navigation.scene.interaction.focused = next
				return true
			}
		}
		if node != nil && (node.widget.kind == .Slider || node.widget.kind == .Divider) && node.widget.on_value != nil {
			value := node.widget.value
			step := max(node.widget.step, 0.01)
			#partial switch event.key {
			case .Left, .Down: value -= step
			case .Right, .Up: value += step
			case .Home: value = 0
			case .End: value = 1
			case: return false
			}
			return state.send(ref, node.widget.on_value(clamp(value, 0, 1)))
		}
	}
	if node == nil || node.edit == nil || node.widget.disabled { return false }
	changed := false
	edit := &node.edit.edit
	if event.kind == .Key_Down && event.key == .Z && .Super in event.modifiers {
		field := node.edit
		pos: int
		ok: bool
		if .Shift in event.modifiers { pos,ok = core.document_redo(&field.history) }
		else { pos,ok = core.document_undo(&field.history) }
		if ok {
			value := core.document_range(&field.history,0,field.history.length)
			defer delete(value)
			if core.text_edit_init(edit,value,edit.mode) != nil { core.document_destroy(&field.history); return true }
			core.text_edit_set_selection(edit,pos,pos)
			reindex(field,0)
			if node.widget.on_text != nil { _ = state.send(ref,node.widget.on_text(core.text_edit_text(edit))) }
		}
		return true
	}
	old_len := len(core.text_edit_text(edit))
	#partial switch event.kind {
	case .Text_Editing:
		_ = core.text_edit_set_composition(edit, event.text, int(event.start), int(event.length))
		return true
	case .Text_Input:
		changed = insert_field(node, event.text)
	case .Key_Down:
		handled: bool
		changed, handled = field_key(node, event, &session.services)
		if !handled { return false }
	case: return false
	}
	if changed {
		value, sel := core.text_edit_text(edit), edit.replaced
		history := &node.edit.history
		if len(history.changes) == 0 { core.document_init(history,node.widget.label) }
		end := sel.end + len(value) - old_len
		if len(history.changes) >= 256 || history.length != old_len ||
		   !core.document_replace(history,sel.start,sel.end,value[sel.start:end]) {
			core.document_init(history,value)
		}
		reindex(node.edit,sel.start)
	}
	if changed && node.widget.on_text != nil { _ = state.send(ref, node.widget.on_text(core.text_edit_text(edit))) }
	return true
}

@(private)
slider_at :: proc(ref: state.Ref($M), node: ^View_Node(M), position: f32) -> bool {
	if node.widget.on_value == nil { return false }
	r := node.layout.bounds
	inset: f32 = 8
	if node.widget.kind == .Divider && node.parent != nil {
		r, inset = node.parent.layout.bounds, r.w / 2
	}
	value := clamp((position - r.x - inset) / max(1, r.w - inset * 2), 0, 1)
	return state.send(ref, node.widget.on_value(value))
}

@(private)
insert_field :: proc(node: ^View_Node($M), input: string) -> bool {
	value := input
	edit := &node.edit.edit
	if limit := node.widget.digit_limit; limit > 0 {
		sel := core.text_edit_selection(edit)
		value = otp_digits(value, limit-len(core.text_edit_text(edit))+sel.end-sel.start)
		if value == "" { core.text_edit_clear_composition(edit); return false }
	}
	changed, _ := core.text_edit_insert(edit, value)
	return changed
}

@(private)
field_key :: proc(node: ^View_Node($M), event: core.Native_Event, services: ^Services) -> (changed, handled: bool) {
	edit := &node.edit.edit
	shift := .Shift in event.modifiers
	if .Super in event.modifiers || (.Control in event.modifiers && .Alt not_in event.modifiers) {
		#partial switch event.key {
		case .A: _ = core.text_edit_apply(edit, .Select_All)
		case .C, .X:
			selected := core.text_edit_selected_text(edit)
			if selected != "" && services->write_clipboard(selected) && event.key == .X {
				changed = core.text_edit_apply(edit, .Delete)
			}
		case .V:
			if value, ok := services->read_clipboard(); ok {
				defer delete(value)
				changed = insert_field(node, value)
			}
		case: return false, false
		}
		return changed, true
	}
	#partial switch event.key {
	case .Left: changed = core.text_edit_apply(edit, .Left, shift)
	case .Right: changed = core.text_edit_apply(edit, .Right, shift)
	case .Home: changed = core.text_edit_apply(edit, .Home, shift)
	case .End: changed = core.text_edit_apply(edit, .End, shift)
	case .Backspace: changed = core.text_edit_apply(edit, .Backspace)
	case .Delete: changed = core.text_edit_apply(edit, .Delete)
	case .Up, .Down:
		if !node.widget.multiline { return false, true }
		caret := field_caret(node)
		cursor := field_offset(node, caret.x, caret.y + caret.h * (1.5 if event.key == .Down else -0.5))
		core.text_edit_set_selection(edit, edit.anchor if shift else cursor, cursor)
	case .Enter:
		if node.widget.multiline { changed, _ = core.text_edit_insert(edit, "\n") }
	case .Escape:
		if core.text_edit_composition(edit).text == "" { return false, false }
		core.text_edit_clear_composition(edit)
	case .Space, .One, .Two, .Three:
		// The following committed text event contains the actual character.
	case: return false, false
	}
	return changed, true
}

@(private)
gutter :: proc(node: ^View_Node($M)) -> f32 {
	return min(48,node.layout.bounds.w/3) if node.widget.code else 0
}

@(private)
field_caret :: proc(node: ^View_Node($M)) -> core.Rect {
	r, field := node.layout.bounds, node.edit
	value := core.text_edit_text(&field.edit)
	composition := core.text_edit_composition(&field.edit)
	position := field.edit.cursor
	if composition.text != "" { position = core.text_edit_selection(&field.edit).start }
	before := value[:position]
	line := line_at(field, position)
	begin := field.lines[line] if len(field.lines)>0 else 0
	size := font_size(node)
	w := node.canvas->text_width(before[begin:], size)
	if composition.text != "" {
		selection := composition.selection.? or_else core.Text_Selection{len(composition.text), len(composition.text)}
		w += node.canvas->text_width(composition.text[:selection.end], size)
	}
	h := node.canvas->line_height(size)
	y := f32(line) * h
	field.shift_x = clamp(field.shift_x, max(0, w - max(0, r.w - 18 - gutter(node))), w)
	field.shift_y = clamp(field.shift_y, max(0, y + h - max(h, r.h - 12)), y)
	return {r.x + gutter(node) + 8 + w - field.shift_x, r.y + 6 + y - field.shift_y, 1, h}
}

@(private)
field_offset :: proc(node: ^View_Node($M), x, y: f32) -> int {
	r, field := node.layout.bounds, node.edit
	value := core.text_edit_text(&field.edit)
	size := font_size(node)
	line := int(max(0, (y - r.y - 6 + field.shift_y) / max(1, node.canvas->line_height(size))))
	if line >= max(1,len(field.lines)) { return len(value) }
	start := field.lines[line] if len(field.lines)>0 else 0
	end := strings.index_byte(value[start:], '\n')
	line_text := value[start:] if end < 0 else value[start:start + end]
	goal := x - r.x - gutter(node) - 8 + field.shift_x
	previous: f32
	iterator := utf8.decode_grapheme_iterator_make(line_text)
	for _, cluster in utf8.decode_grapheme_iterate(&iterator) {
		width := node.canvas->text_width(line_text[:cluster.byte_index + len(cluster.text)], size)
		if goal < (previous + width) / 2 { return start + cluster.byte_index }
		previous = width
	}
	return start + len(line_text)
}

@(private)
paint_field :: proc(node: ^View_Node($M), focused: bool) {
	if node.edit == nil { return }
	r, field, canvas := node.layout.bounds, node.edit, node.canvas
	p, size := node.colors.colors, font_size(node)
	value := core.text_edit_text(&field.edit)
	if !focused && value == "" {
		canvas->text(node.widget.placeholder, r.x + 8, r.y + 6, size, p.muted, r.w - 16)
		return
	}
	h := canvas->line_height(size)
	caret := field_caret(node)
	x, y := r.x + gutter(node) + 8 - field.shift_x, r.y + 6 - field.shift_y
	selection := core.text_edit_selection(&field.edit)
	composition := core.text_edit_composition(&field.edit)
	canvas->set_clip(core.intersect(node.layout.clip, {r.x + gutter(node) + 7, r.y + 4, max(0, r.w - 14 - gutter(node)), max(0, r.h - 8)}))
	visible := clamp(int((node.layout.clip.y-y)/max(1,h)),0,max(0,len(field.lines)-1))
	start := field.lines[visible] if len(field.lines)>0 else 0
	y += f32(visible)*h
	value = value[start:]
	for line in strings.split_iterator(&value, "\n") {
		if y >= node.layout.clip.y + node.layout.clip.h { break }
		end := start + len(line)
		first, last := clamp(selection.start - start, 0, len(line)), clamp(selection.end - start, 0, len(line))
		if focused && first != last {
			a := canvas->text_width(line[:first], size)
			b := canvas->text_width(line[:last], size)
			fill(canvas, {x + a, y, b - a, h}, p.hover)
		}
		if focused && composition.text != "" && selection.start >= start && selection.start <= end {
			before := canvas->text_width(line[:first], size)
			width := canvas->text_width(composition.text, size)
			canvas->text(line[:first], x, y, size, p.ink)
			canvas->text(composition.text, x + before, y, size, p.focus)
			canvas->text(line[last:], x + before + width, y, size, p.ink)
			fill(canvas, {x + before, y + h - 1, width, 1}, p.focus)
		} else {
			if node.widget.code { paint_code_line(canvas,line,x,y,size,p) }
			else { canvas->text(line, x, y, size, p.ink) }
		}
		y += h
		start = end + 1
	}
	if focused { fill(canvas, caret, p.focus) }
	if node.widget.code {
		canvas->set_clip(core.intersect(node.layout.clip,{r.x+2,r.y+3,gutter(node),max(0,r.h-6)}))
		fill(canvas,{r.x+2,r.y+3,gutter(node),max(0,r.h-6)},p.sidebar)
		for i in visible..<len(field.lines) {
			top := r.y+6+f32(i)*h-field.shift_y
			if top >= r.y+r.h { break }
			number: [32]byte
			canvas->text(fmt.bprintf(number[:],"%d",i+1),r.x+6,top,size,p.muted,gutter(node)-4)
		}
	}
}

@(private)
line_at :: proc(field: ^Field_State, position: int) -> int {
	low, high := 0, len(field.lines)
	for low+1 < high {
		mid := (low+high)/2
		if field.lines[mid] > position { high = mid } else { low = mid }
	}
	return low
}

@(private)
reindex :: proc(field: ^Field_State, start: int) {
	if field.edit.mode != .Multi_Line { clear(&field.lines); return }
	value := core.text_edit_text(&field.edit)
	if len(field.lines)==0 { append(&field.lines,0) }
	resize(&field.lines,line_at(field,start)+1)
	for i := start; i < len(value); i += 1 {
		if value[i]=='\n' { append(&field.lines,i+1) }
	}
}
