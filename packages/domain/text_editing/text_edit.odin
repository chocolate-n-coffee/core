package text_editing

import "core:mem"
import "core:strings"
import "core:unicode/utf8"

Text_Edit_Mode :: enum { Single_Line, Multi_Line }
Text_Edit_Action :: enum { Left, Right, Home, End, Select_All, Backspace, Delete }

// A half-open range of UTF-8 byte offsets.
Text_Selection :: struct { start, end: int }
Text_Composition :: struct { text: string, selection: Maybe(Text_Selection) }

// The zero value is an empty single-line editor. Edit through the procedures
// below, and read anchor and cursor as byte offsets. Keep a single owner for
// each editor and call text_edit_destroy when that owner is done.
Text_Edit :: struct {
	anchor, cursor: int,
	replaced: Text_Selection,
	mode: Text_Edit_Mode,
	buffer, preedit: [dynamic]byte,
	preedit_selection: Maybe(Text_Selection),
	allocator: mem.Allocator,
}

// Initializes or resets an editor. The initial cursor is at the end.
text_edit_init :: proc(edit: ^Text_Edit, initial := "", mode := Text_Edit_Mode.Single_Line,
	allocator := context.allocator) -> mem.Allocator_Error {
	next := Text_Edit{mode = mode, allocator = allocator}
	if _, err := text_edit_insert(&next, initial); err != nil { return err }
	text_edit_destroy(edit)
	edit^ = next
	return nil
}

text_edit_destroy :: proc(edit: ^Text_Edit) {
	delete(edit.buffer)
	delete(edit.preedit)
	edit^ = {}
}

// Text getters return borrowed views valid until the corresponding buffer is
// edited or destroyed. Copy the string to keep it beyond that lifetime.
text_edit_text :: proc(edit: ^Text_Edit) -> string {
	return string(edit.buffer[:])
}

text_edit_selection :: proc(edit: ^Text_Edit) -> Text_Selection {
	return {min(edit.anchor, edit.cursor), max(edit.anchor, edit.cursor)}
}

text_edit_selected_text :: proc(edit: ^Text_Edit) -> string {
	sel := text_edit_selection(edit)
	return text_edit_text(edit)[sel.start:sel.end]
}

// Clamp hit-tested offsets to the text and snap each to a grapheme start.
text_edit_set_selection :: proc(edit: ^Text_Edit, anchor, cursor: int) {
	value := text_edit_text(edit)
	edit.anchor = text_edit_grapheme_at(value, anchor).start
	edit.cursor = text_edit_grapheme_at(value, cursor).start
	text_edit_clear_composition(edit)
}

// Returns whether the committed text changed. Extend keeps the anchor fixed
// for movement. Home and End target the current logical line.
text_edit_apply :: proc(edit: ^Text_Edit, action: Text_Edit_Action, extend := false) -> bool {
	text_edit_clear_composition(edit)
	value := text_edit_text(edit)
	sel := text_edit_selection(edit)
	cursor := edit.cursor
	switch action {
	case .Left:
		cursor = sel.start if !extend && sel.start != sel.end else text_edit_grapheme_at(value, cursor - 1).start
	case .Right:
		cursor = sel.end if !extend && sel.start != sel.end else text_edit_grapheme_at(value, cursor).end
	case .Home:
		cursor = strings.last_index_byte(value[:cursor], '\n') + 1
	case .End:
		newline := strings.index_byte(value[cursor:], '\n')
		cursor = len(value) if newline < 0 else cursor + newline
	case .Select_All:
		edit.anchor, edit.cursor = 0, len(value)
		return false
	case .Backspace, .Delete:
		if sel.start == sel.end {
			if action == .Backspace {
				sel.start = text_edit_grapheme_at(value, cursor - 1).start
			} else {
				sel.end = text_edit_grapheme_at(value, cursor).end
			}
		}
		if sel.start == sel.end { return false }
		edit.replaced = sel
		copy(edit.buffer[sel.start:], edit.buffer[sel.end:])
		resize(&edit.buffer, len(value) - (sel.end - sel.start))
		text_edit_collapse_after_change(edit, sel.start)
		return true
	}
	edit.cursor = cursor
	if !extend { edit.anchor = cursor }
	return false
}

// Replaces the selection with committed keyboard or clipboard text. Line
// breaks become LF in multiline fields or spaces in single-line fields.
// Malformed UTF-8 and NUL bytes are replaced with U+FFFD. Empty input only
// clears preedit. Input may borrow from either of the editor's buffers.
text_edit_insert :: proc(edit: ^Text_Edit, input: string) -> (changed: bool, err: mem.Allocator_Error) {
	if len(input) == 0 {
		text_edit_clear_composition(edit)
		return false, nil
	}
	value := text_edit_text(edit)
	sel := text_edit_selection(edit)
	edit.replaced = sel
	remaining := len(value) - (sel.end - sel.start)
	if len(input) > max(int) - remaining { return false, .Out_Of_Memory }

	// Stage short commits before moving the tail. Input may alias either buffer,
	// and each malformed byte can expand to three bytes of UTF-8.
	short_commit :: 64
	if len(input) <= short_commit {
		storage: [3 * short_commit]byte = ---
		staged := mem.buffer_from_slice(storage[:])
		err = text_edit_append_normalized(&staged, input, edit.mode)
		if err != nil { return }
		if len(staged) > max(int) - remaining { return false, .Out_Of_Memory }
		cursor := sel.start + len(staged)
		changed = string(staged[:]) != value[sel.start:sel.end]
		if changed {
			n := remaining + len(staged)
			old := len(value)
			if n > cap(edit.buffer) {
				if edit.buffer == nil { edit.buffer.allocator = text_edit_allocator(edit) }
				capacity := max(n, min(cap(edit.buffer), max(int) / 2) * 2, 16)
				err = reserve(&edit.buffer, capacity)
				if err != nil { return false, err }
			}
			if n > old { resize(&edit.buffer, n) }
			copy(edit.buffer[cursor:n], edit.buffer[sel.end:old])
			copy(edit.buffer[sel.start:cursor], staged[:])
			if n < old { resize(&edit.buffer, n) }
		}
		text_edit_collapse_after_change(edit, cursor)
		text_edit_clear_composition(edit)
		return changed, nil
	}

	// Large pastes normalize directly into the new buffer.
	next := make([dynamic]byte, 0, remaining + len(input), text_edit_allocator(edit)) or_return
	defer if next != nil { delete(next) }
	_, err = append(&next, value[:sel.start])
	if err != nil { return }
	err = text_edit_append_normalized(&next, input, edit.mode)
	if err != nil { return }
	cursor := len(next)
	changed = string(next[sel.start:cursor]) != value[sel.start:sel.end]
	if changed {
		if _, err = append(&next, value[sel.end:]); err != nil { return false, err }
		delete(edit.buffer)
		edit.buffer, next = next, nil
	}
	text_edit_collapse_after_change(edit, cursor)
	text_edit_clear_composition(edit)
	return changed, nil
}

// The preedit text is an overlay at the committed selection. Its optional
// selection is expressed in UTF-8 bytes within the preedit text.
text_edit_composition :: proc(edit: ^Text_Edit) -> Text_Composition {
	return {string(edit.preedit[:]), edit.preedit_selection}
}

// start and length count Unicode code points, as in an SDL text editing event.
// Negative start marks an unavailable selection. Negative length is a caret.
// An empty update cancels preedit. The committed text and selection stay intact.
text_edit_set_composition :: proc(edit: ^Text_Edit, input: string, start := -1, length := 0) -> mem.Allocator_Error {
	if len(input) == 0 {
		text_edit_clear_composition(edit)
		return nil
	}
	if !utf8.valid_string(input) || strings.index_byte(input, 0) >= 0 { return .Invalid_Argument }
	next := make([dynamic]byte, len(input), text_edit_allocator(edit)) or_return
	copy(next[:], input)

	selection: Maybe(Text_Selection)
	if start >= 0 {
		first := utf8.rune_offset(input, start)
		if first < 0 { first = len(input) }
		last := utf8.rune_offset(input, max(length, 0), first)
		if last < 0 { last = len(input) }
		selection = Text_Selection{first, last}
	}
	text_edit_clear_composition(edit)
	edit.preedit, edit.preedit_selection = next, selection
	return nil
}

text_edit_clear_composition :: proc(edit: ^Text_Edit) {
	delete(edit.preedit)
	edit.preedit, edit.preedit_selection = nil, nil
}

@(private)
text_edit_allocator :: proc(edit: ^Text_Edit) -> mem.Allocator {
	return context.allocator if edit.allocator.procedure == nil else edit.allocator
}

@(private)
text_edit_grapheme_at :: proc(value: string, byte_offset: int) -> Text_Selection {
	offset := clamp(byte_offset, 0, len(value))
	if offset == len(value) { return {offset, offset} }
	// Normalized line breaks are always grapheme boundaries.
	line_start := strings.last_index_byte(value[:offset], '\n') + 1
	it := utf8.decode_grapheme_iterator_make(value[line_start:])
	for _, cluster in utf8.decode_grapheme_iterate(&it) {
		start := line_start + cluster.byte_index
		end := start + len(cluster.text)
		if offset < end { return {start, end} }
	}
	return {offset, offset}
}

@(private)
text_edit_collapse_after_change :: proc(edit: ^Text_Edit, offset: int) {
	// An edit can join text on either side into a new cluster.
	cluster := text_edit_grapheme_at(text_edit_text(edit), offset)
	cursor := cluster.end if cluster.start < offset else cluster.start
	edit.anchor, edit.cursor = cursor, cursor
}

@(private)
text_edit_append_normalized :: proc(dst: ^[dynamic]byte, input: string, mode: Text_Edit_Mode) -> mem.Allocator_Error {
	start, offset := 0, 0
	line_break := "\n" if mode == .Multi_Line else " "
	for offset < len(input) {
		ch, width := utf8.decode_rune(input[offset:])
		replacement: string
		switch ch {
		case '\r', '\n', '\v', '\f', '\u0085', '\u2028', '\u2029':
			replacement = line_break
			if ch == '\r' && offset + width < len(input) && input[offset + width] == '\n' {
				width += 1
			}
		case 0:
			replacement = "\uFFFD"
		case utf8.RUNE_ERROR:
			if width == 1 { replacement = "\uFFFD" }
		}
		if replacement != "" {
			if _, err := append(dst, input[start:offset]); err != nil { return err }
			if _, err := append(dst, replacement); err != nil { return err }
			start = offset + width
		}
		offset += width
	}
	_, err := append(dst, input[start:])
	return err
}
