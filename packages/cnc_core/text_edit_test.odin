#+build !js
package cnc_core

import "core:mem"
import "core:testing"

@(test)
text_edit_moves_and_deletes_graphemes :: proc(t: ^testing.T) {
	accent :: "e\u0301"
	family :: "👩‍👩‍👧‍👦"
	flag :: "🇮🇩"
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "a" + accent + family + flag + "z"), mem.Allocator_Error.None)

	text_edit_apply(&edit, .Home)
	for boundary in ([5]int{1, 1 + len(accent), 1 + len(accent + family), 1 + len(accent + family + flag),
		len("a" + accent + family + flag + "z")}) {
		testing.expect(t, !text_edit_apply(&edit, .Right))
		testing.expect_value(t, edit.cursor, boundary)
	}
	text_edit_apply(&edit, .Right)
	testing.expect_value(t, edit.cursor, len(text_edit_text(&edit)))
	text_edit_apply(&edit, .Left)
	testing.expect_value(t, edit.cursor, 1 + len(accent + family + flag))
	testing.expect(t, text_edit_apply(&edit, .Backspace))
	testing.expect_value(t, text_edit_text(&edit), "a" + accent + family + "z")
	testing.expect_value(t, edit.cursor, 1 + len(accent + family))

	// The first offset lands before the combining mark and the second within it.
	text_edit_set_selection(&edit, 2, 3)
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{1, 1})
	testing.expect(t, text_edit_apply(&edit, .Delete))
	testing.expect_value(t, text_edit_text(&edit), "a" + family + "z")
}

@(test)
text_edit_replaces_reverse_selection_and_collapses_arrows :: proc(t: ^testing.T) {
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "aé字z"), mem.Allocator_Error.None)
	text_edit_set_selection(&edit, 6, 6)
	text_edit_apply(&edit, .Left, extend = true)
	text_edit_apply(&edit, .Left, extend = true)
	testing.expect_value(t, edit.anchor, 6)
	testing.expect_value(t, edit.cursor, 1)
	testing.expect_value(t, text_edit_selected_text(&edit), "é字")

	text_edit_apply(&edit, .Right)
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{6, 6})
	text_edit_set_selection(&edit, 6, 1)
	text_edit_apply(&edit, .Left)
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{1, 1})

	text_edit_set_selection(&edit, 6, 1)
	changed, err := text_edit_insert(&edit, "☕")
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&edit), "a☕z")
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{4, 4})
	text_edit_set_selection(&edit, min(int), max(int))
	testing.expect_value(t, text_edit_selected_text(&edit), "a☕z")
	text_edit_apply(&edit, .Home)
	testing.expect(t, !text_edit_apply(&edit, .Backspace))
	text_edit_apply(&edit, .End)
	testing.expect(t, !text_edit_apply(&edit, .Delete))
	text_edit_apply(&edit, .Select_All)
	changed, err = text_edit_insert(&edit, text_edit_selected_text(&edit))
	testing.expect(t, !changed && err == nil)
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{5, 5})
	text_edit_apply(&edit, .Select_All)
	testing.expect(t, text_edit_apply(&edit, .Backspace))
	testing.expect_value(t, text_edit_text(&edit), "")
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{0, 0})
}

@(test)
text_edit_normalizes_committed_line_breaks :: proc(t: ^testing.T) {
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	changed, err := text_edit_insert(&edit, "a\r\nβ\rc\n\u2028d\x00\xff")
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&edit), "a β c  d\uFFFD\uFFFD")

	testing.expect_value(t, text_edit_init(&edit, "a\r\nβ\rc\n", .Multi_Line), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_text(&edit), "a\nβ\nc\n")
	text_edit_apply(&edit, .Home)
	testing.expect_value(t, edit.cursor, 7)
	text_edit_set_selection(&edit, 4, 4)
	text_edit_apply(&edit, .Home, extend = true)
	testing.expect_value(t, edit.cursor, 2)
	testing.expect_value(t, text_edit_selected_text(&edit), "β")
	text_edit_apply(&edit, .End)
	testing.expect_value(t, text_edit_selection(&edit), Text_Selection{4, 4})
	text_edit_apply(&edit, .Right)
	testing.expect_value(t, edit.cursor, 5)
	testing.expect(t, text_edit_apply(&edit, .Backspace))
	testing.expect_value(t, text_edit_text(&edit), "a\nβc\n")
}

@(test)
text_edit_keeps_caret_on_boundary_after_clusters_join :: proc(t: ^testing.T) {
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "\u0301b"), mem.Allocator_Error.None)
	text_edit_apply(&edit, .Home)
	changed, err := text_edit_insert(&edit, "e")
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, edit.cursor, len("e\u0301"))
	testing.expect(t, text_edit_apply(&edit, .Backspace))
	testing.expect_value(t, text_edit_text(&edit), "b")

	testing.expect_value(t, text_edit_init(&edit, "🇮\n🇩", .Multi_Line), mem.Allocator_Error.None)
	text_edit_apply(&edit, .Home)
	testing.expect(t, text_edit_apply(&edit, .Backspace))
	testing.expect_value(t, text_edit_text(&edit), "🇮🇩")
	testing.expect_value(t, edit.cursor, len("🇮🇩"))
}

@(test)
text_edit_handles_composition_separately_from_committed_text :: proc(t: ^testing.T) {
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "abc"), mem.Allocator_Error.None)
	text_edit_set_selection(&edit, 2, 1)
	testing.expect_value(t, text_edit_set_composition(&edit, "e\u0301字", 1, 1), mem.Allocator_Error.None)
	preedit := text_edit_composition(&edit)
	testing.expect_value(t, preedit.text, "e\u0301字")
	testing.expect_value(t, preedit.selection, Maybe(Text_Selection)(Text_Selection{1, 3}))
	testing.expect_value(t, text_edit_text(&edit), "abc")
	testing.expect_value(t, text_edit_selected_text(&edit), "b")

	testing.expect_value(t, text_edit_set_composition(&edit, preedit.text, max(int), max(int)), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_composition(&edit).selection, Maybe(Text_Selection)(Text_Selection{6, 6}))
	testing.expect_value(t, text_edit_set_composition(&edit, "字", 0, -1), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_composition(&edit).selection, Maybe(Text_Selection)(Text_Selection{0, 0}))
	testing.expect_value(t, text_edit_set_composition(&edit, "字"), mem.Allocator_Error.None)
	testing.expect(t, text_edit_composition(&edit).selection == nil)
	testing.expect_value(t, text_edit_set_composition(&edit, "\xff"), mem.Allocator_Error.Invalid_Argument)
	testing.expect_value(t, text_edit_composition(&edit).text, "字")
	testing.expect_value(t, text_edit_set_composition(&edit, ""), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_composition(&edit).text, "")
	testing.expect_value(t, text_edit_selected_text(&edit), "b")

	testing.expect_value(t, text_edit_set_composition(&edit, "あ", 0, 1), mem.Allocator_Error.None)
	changed, err := text_edit_insert(&edit, text_edit_composition(&edit).text)
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&edit), "aあc")
	testing.expect_value(t, edit.cursor, 4)
	testing.expect_value(t, text_edit_composition(&edit).text, "")
}

@(test)
text_edit_buffers_have_independent_ownership :: proc(t: ^testing.T) {
	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	allocator := mem.tracking_allocator(&tracking)
	first, second: Text_Edit
	source := [?]byte{'a', 'b', 'c'}
	testing.expect_value(t, text_edit_init(&first, string(source[:]), allocator = allocator), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_init(&second, text_edit_text(&first), allocator = allocator), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_set_composition(&first, string(source[:])), mem.Allocator_Error.None)
	source[0] = 'x'
	testing.expect_value(t, text_edit_text(&first), "abc")
	testing.expect_value(t, text_edit_composition(&first).text, "abc")
	text_edit_set_selection(&first, 2, 1)
	changed, err := text_edit_insert(&first, text_edit_text(&first))
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&first), "aabcc")
	testing.expect_value(t, text_edit_init(&first, text_edit_text(&first)[1:4], allocator = allocator), mem.Allocator_Error.None)
	testing.expect_value(t, text_edit_text(&first), "abc")
	text_edit_destroy(&first)
	text_edit_destroy(&first)
	testing.expect_value(t, text_edit_text(&second), "abc")
	text_edit_destroy(&second)
	testing.expect_value(t, tracking.current_memory_allocated, 0)
}

@(test)
text_edit_preserves_state_on_allocation_failure :: proc(t: ^testing.T) {
	Failing_Allocator :: struct {
		backing: mem.Allocator,
		remaining: int,
	}
	allocate :: proc(data: rawptr, mode: mem.Allocator_Mode, size, alignment: int,
		old_memory: rawptr, old_size: int, loc := #caller_location) -> ([]byte, mem.Allocator_Error) {
		state := (^Failing_Allocator)(data)
		#partial switch mode {
		case .Alloc, .Alloc_Non_Zeroed, .Resize, .Resize_Non_Zeroed:
			if state.remaining == 0 { return nil, .Out_Of_Memory }
			state.remaining -= 1
		}
		return state.backing.procedure(state.backing.data, mode, size, alignment, old_memory, old_size, loc)
	}

	tracking: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracking, context.allocator)
	defer mem.tracking_allocator_destroy(&tracking)
	failing := Failing_Allocator{mem.tracking_allocator(&tracking), 3}
	allocator := mem.Allocator{allocate, &failing}
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "abc", allocator = allocator), mem.Allocator_Error.None)
	text_edit_set_selection(&edit, 2, 1)
	testing.expect_value(t, text_edit_set_composition(&edit, "あ"), mem.Allocator_Error.None)
	live_bytes := tracking.current_memory_allocated

	// A large paste allocates once, then fails while expanding malformed bytes.
	paste: [65]byte
	changed, err := text_edit_insert(&edit, string(paste[:]))
	testing.expect(t, !changed)
	testing.expect_value(t, err, mem.Allocator_Error.Out_Of_Memory)
	testing.expect_value(t, tracking.current_memory_allocated, live_bytes)

	// A short commit also leaves both buffers intact if reserve fails.
	changed, err = text_edit_insert(&edit, "0123456789abcdef")
	testing.expect(t, !changed)
	testing.expect_value(t, err, mem.Allocator_Error.Out_Of_Memory)
	testing.expect_value(t, tracking.current_memory_allocated, live_bytes)
	testing.expect_value(t, text_edit_set_composition(&edit, "字"), mem.Allocator_Error.Out_Of_Memory)
	testing.expect_value(t, text_edit_init(&edit, "reset", allocator = allocator), mem.Allocator_Error.Out_Of_Memory)
	testing.expect_value(t, text_edit_text(&edit), "abc")
	testing.expect_value(t, text_edit_selected_text(&edit), "b")
	testing.expect_value(t, edit.cursor, 1)
	testing.expect_value(t, text_edit_composition(&edit).text, "あ")
}

@(test)
text_edit_reuses_capacity_and_stages_borrowed_input :: proc(t: ^testing.T) {
	edit: Text_Edit
	defer text_edit_destroy(&edit)
	testing.expect_value(t, text_edit_init(&edit, "abcdef"), mem.Allocator_Error.None)
	initial := raw_data(edit.buffer)
	text_edit_set_selection(&edit, 1, 2)
	changed, err := text_edit_insert(&edit, text_edit_text(&edit)[3:])
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&edit), "adefcdef")
	text_edit_set_selection(&edit, 1, 6)
	changed, err = text_edit_insert(&edit, "z")
	testing.expect(t, changed && err == nil)
	testing.expect_value(t, text_edit_text(&edit), "azef")
	testing.expect(t, raw_data(edit.buffer) == initial)

	text_edit_apply(&edit, .End)
	for i in 0..<5 {
		changed, err = text_edit_insert(&edit, text_edit_text(&edit))
		testing.expect(t, changed && err == nil)
	}
	testing.expect_value(t, edit.cursor, 128)
	for i in 0..<32 {
		testing.expect_value(t, text_edit_text(&edit)[4*i:4*i+4], "azef")
	}
}

@(test)
piece_table_undo_branch_and_utf8_boundaries :: proc(t: ^testing.T) {
	doc: Document
	document_init(&doc,"aéz")
	defer document_destroy(&doc)
	testing.expect(t,!document_replace(&doc,2,3,"x"))
	testing.expect(t,document_replace(&doc,1,3,"☕"))
	testing.expect(t,document_replace(&doc,0,4,"OK"))
	_,ok := document_undo(&doc)
	testing.expect(t,ok)
	result := document_range(&doc,0,doc.length)
	defer delete(result)
	testing.expect_value(t,result,"a☕z")
	_,ok = document_redo(&doc)
	testing.expect(t,ok)
	_,_ = document_undo(&doc)
	_,_ = document_undo(&doc)
	testing.expect(t,document_replace(&doc,3,3,"!"))
	_,ok = document_redo(&doc)
	testing.expect(t,!ok)
	last := document_range(&doc,0,doc.length)
	defer delete(last)
	testing.expect_value(t,last,"aé!z")
}

@(test)
large_document_preserves_backing_storage :: proc(t: ^testing.T) {
	data := make([]byte,10*1024*1024)
	defer delete(data)
	for &b in data { b='a' }
	doc: Document
	document_init(&doc,string(data))
	defer document_destroy(&doc)
	original := raw_data(doc.original)
	for i in 0..<100 {
		testing.expect(t,document_replace(&doc,5*1024*1024,5*1024*1024,"x"))
	}
	testing.expect(t,doc.length==len(data)+100 && raw_data(doc.pieces[0])==original)
	last := document_range(&doc,5*1024*1024-1,5*1024*1024+2)
	defer delete(last)
	testing.expect_value(t,last,"axx")
}
