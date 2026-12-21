package main

import "core:os"
import ui "cnc:cnc_ui"

PROJECT_TITLE :: "CNC Workspace"

Note :: struct {
	title, subtitle, detail: string,
	paragraphs: []string,
}

notes := [?]Note{
	{
		"Along the coast", "Location journal",
		"An early draft about a walking route and the details worth returning to.",
		{
			"The path starts behind the workshop, where the pavement gives way to gravel. Past the first bend, the roofs drop away and the whole bay comes into view. From here you can see how the road follows the line of the old embankment.",
			"At low tide there is a narrow strip of sand below the steps. Pieces of green glass collect near the rocks. They look especially bright when the sky is grey. Farther down, the wind catches in the grass and makes it hard to hear the water.",
			"The map marks a footbridge, although the only crossing on this part of the path is a pair of rough boards. Take the steps down slowly. They are worn smooth in the middle and hold water for hours after the rain.",
			"On the way back, stop at the gate above the orchard. The view from there explains the shape of the fields better than the map does. The trees are planted in short rows that turn a little towards the sea.",
			"Next trip: bring a pencil that writes in the rain and leave enough time to take the inland route home.",
		},
	},
	{
		"Workshop inventory", "Material notes",
		"A working list of the containers, paper stock, and equipment on the back shelves.",
		{
			"The shallow drawers are for sheets that need to lie flat. Keep the heavy stock on the bottom shelf so it can be moved without lifting it over the table.",
			"There are two boxes of small clips by the cutting mat. The larger ones leave marks on soft paper, so set aside a sheet of scrap stock to use as a guard.",
		},
	},
	{
		"Next visit", "Planning",
		"Loose tasks for a second visit, with the route left open until the weather is clear.",
		{
			"Check the tide and start at the north end if the steps are clear. The inland path is a shorter option on a windy day.",
			"Ask about the names of the old roads before heading out. The signs on the newer map miss a few turns that people still describe by name.",
		},
	},
}

NAV_START :: 60
NAV_ROW   :: 56
PAGE_TEXT :: 17
LINE      :: 25

Demo :: struct {
	selected: int,
}

main :: proc() {
	state: Demo
	if !ui.run({
		title = PROJECT_TITLE,
		status = "Field notes  /  Local workspace",
		user = &state,
		measure = measure,
		draw = draw,
		click = click,
	}) { os.exit(1) }
}

measure :: proc(canvas: ^ui.Canvas, view: ui.View, width: f32, user: rawptr) -> f32 {
	state := cast(^Demo)user
	note := notes[state.selected]
	switch view {
	case .Navigation: return NAV_START + NAV_ROW * len(notes) + 16
	case .Inspector: return inspector(canvas, {0, 0, width, 0}, note, false)
	case .Content: return document(canvas, {0, 0, width, 0}, note, false)
	}
	return 0
}

draw :: proc(canvas: ^ui.Canvas, view: ui.View, bounds: ui.Rect, user: rawptr) {
	state := cast(^Demo)user
	note := notes[state.selected]
	switch view {
	case .Navigation: navigation(canvas, bounds, state.selected)
	case .Inspector: inspector(canvas, bounds, note, true)
	case .Content: document(canvas, bounds, note, true)
	}
}

click :: proc(view: ui.View, x, y: f32, user: rawptr) -> bool {
	if view != .Navigation || x < 12 || x >= ui.NAV_WIDTH - 12 || y < NAV_START { return false }
	index := int((y - NAV_START) / NAV_ROW)
	state := cast(^Demo)user
	if index >= len(notes) || index == state.selected { return false }
	state.selected = index
	return true
}

navigation :: proc(canvas: ^ui.Canvas, bounds: ui.Rect, selected: int) {
	ui.text(canvas, "Field notes", bounds.x + 18, bounds.y + 19, 22, ui.INK, bounds.w - 36)
	for note, i in notes {
		y := bounds.y + NAV_START + f32(i * NAV_ROW)
		if i == selected { ui.fill(canvas, {bounds.x + 12, y, bounds.w - 24, NAV_ROW - 4}, ui.ACCENT) }
		ui.text(canvas, note.title, bounds.x + 21, y + 10, 16, ui.INK, bounds.w - 42)
		ui.text(canvas, note.subtitle, bounds.x + 21, y + 30, 13, ui.MUTED, bounds.w - 42)
	}
}

inspector :: proc(canvas: ^ui.Canvas, bounds: ui.Rect, note: Note, paint: bool) -> f32 {
	x, y, width := bounds.x + 18, bounds.y + 18, bounds.w - 36
	if paint {
		ui.text(canvas, "Details", x, y, 20, ui.INK, width)
		ui.fill(canvas, {x, y + 36, width, 1}, ui.BORDER)
		ui.text(canvas, note.subtitle, x, y + 52, 15, ui.INK, width)
	}
	height := ui.paragraph(canvas, note.detail, {x, y + 81, width, 0}, 15, 22, ui.MUTED, paint)
	return height + 120
}

document :: proc(canvas: ^ui.Canvas, bounds: ui.Rect, note: Note, paint: bool) -> f32 {
	width := max(0, min(bounds.w - 40, 680))
	x, y := bounds.x + (bounds.w - width) / 2, bounds.y + 22
	pad := min(44, width / 9)
	text_width := width - 2 * pad

	// Measure before painting so the paper reaches past the last paragraph.
	paragraphs_height: f32
	for paragraph in note.paragraphs {
		paragraphs_height += ui.paragraph(canvas, paragraph, {0, 0, text_width, 0}, PAGE_TEXT, LINE, ui.INK, false) + 14
	}
	page_height := max(620, 150 + paragraphs_height)
	if paint {
		ui.fill(canvas, {x, y, width, page_height}, ui.BORDER)
		ui.fill(canvas, {x + 1, y + 1, width - 2, page_height - 2}, ui.SURFACE)
		ui.text(canvas, note.subtitle, x + pad, y + 38, 15, ui.MUTED, text_width)
		ui.text(canvas, note.title, x + pad, y + 66, 31, ui.INK, text_width)

		text_y := y + 120
		for paragraph in note.paragraphs {
			text_y += ui.paragraph(canvas, paragraph, {x + pad, text_y, text_width, 0}, PAGE_TEXT, LINE, ui.INK) + 14
		}
	}
	return page_height + 44
}
