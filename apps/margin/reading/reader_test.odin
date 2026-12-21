package reading

import "core:testing"

@(test)
only_valid_chapter_changes_emit_events :: proc(t: ^testing.T) {
	book: [2]Chapter
	before := Reader{chapter = 1, tab = .Notebook}
	for index in ([3]int{-1, 1, 2}) {
		after, event := select(before, Select_Chapter(index), book[:])
		testing.expect(t, after == before && event == nil)
	}
	after, event := select(before, Select_Chapter(0), book[:])
	testing.expect_value(t, after, Reader{0, .Notebook})
	testing.expect_value(t, event, Event(Chapter_Changed{1, 0}))
	again, selected := select(after, Select_Tab(.Notebook), book[:])
	testing.expect(t, again == after && selected == Event(Tab_Selected(.Notebook)))
}
