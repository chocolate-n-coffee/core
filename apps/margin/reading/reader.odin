package reading

Chapter :: struct {
	number, heading, title, stage, words: string,
	scene, location, note, question: string,
	characters: []string,
	paragraphs: []string,
}

Tab :: enum { Scene, Notebook }
Reader :: struct { chapter: int, tab: Tab }

Select_Chapter :: distinct int
Select_Tab :: distinct Tab
Request :: union {Select_Chapter, Select_Tab}

Chapter_Changed :: struct { previous, current: int }
Tab_Selected :: distinct Tab
Event :: union {Chapter_Changed, Tab_Selected}

// Selecting the current chapter preserves the reading position. Selecting a
// tab again intentionally returns the inspector to the start of its notes.
select :: proc(before: Reader, request: Request, chapters: []Chapter) -> (Reader, Event) {
	after := before
	switch value in request {
	case Select_Chapter:
		index := int(value)
		if index < 0 || index >= len(chapters) || index == before.chapter { return before, nil }
		after.chapter = index
		return after, Chapter_Changed{before.chapter, index}
	case Select_Tab:
		if Tab(value) != .Scene && Tab(value) != .Notebook { return before, nil }
		after.tab = Tab(value)
		return after, Tab_Selected(after.tab)
	}
	return before, nil
}
