package main

import "core:fmt"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import style "cnc:cnc_style"
import ui "cnc:cnc_ui"

Story :: enum { Button, Tabs, Scaffold }
STORY_NAMES := [Story]string{.Button = "Button", .Tabs = "Tabs", .Scaffold = "Scaffold"}

RUN_ACTION :: core.ID(101)
TOGGLE_ACTION :: core.ID(102)
SCENE_TAB :: core.ID(201)
LOCKED_TAB :: core.ID(202)
NOTES_TAB :: core.ID(203)
DRAFT_CHAPTER :: core.ID(301)
REVIEW_CHAPTER :: core.ID(302)

Preview_Snapshot :: struct {
	story: Story,
	scene: core.Scene_State,
	selection: core.ID,
	count: int,
	disabled: bool,
}

Trace :: struct {
	event: core.Scene_Event,
	snapshot: Preview_Snapshot,
}

Catalog_Event :: struct { story: Story }
Catalog_Command :: enum { Restart }
Preview_Command :: enum { None }

catalog_transition :: proc(before: Story, event: Catalog_Event) -> (Story, Maybe(Catalog_Command)) {
	return event.story, Catalog_Command.Restart
}

restart_preview :: proc(user: rawptr, parent: state.Ref(Catalog_Event), command: Catalog_Command) {
	book := cast(^Book)user
	state.stop(&book.runtime, book.preview.ref.id)
	story := book.catalog.snapshot
	initial := Preview_Snapshot{story = story, scene = {preset = .Sidebar_To_Top}}
	switch story {
	case .Button:
	case .Tabs: initial.selection = SCENE_TAB
	case .Scaffold: initial.selection = DRAFT_CHAPTER
	}
	_ = state.start(&book.runtime, &book.preview, initial, {preview_transition, nil, nil}, parent.id)
	_ = state.subscribe(&book.preview, record, user)
	book.trace_count = 0
	book.log_offset = 0
}

preview_transition :: proc(before: Preview_Snapshot, event: core.Scene_Event) -> (Preview_Snapshot, Maybe(Preview_Command)) {
	after := before
	activation: core.ID
	after.scene, activation = core.scene_transition(before.scene, event)
	switch activation {
	case RUN_ACTION: after.count += 1
	case TOGGLE_ACTION: after.disabled = !before.disabled
	case SCENE_TAB, NOTES_TAB, DRAFT_CHAPTER, REVIEW_CHAPTER:
		after.selection = activation
		if activation == DRAFT_CHAPTER || activation == REVIEW_CHAPTER {
			after.scene.scroll[.Content] = 0
			core.close_drawer(&after.scene)
		}
	}
	return after, nil
}

record :: proc(user: rawptr, event: core.Scene_Event, before, after: Preview_Snapshot) {
	book := cast(^Book)user
	book.trace[book.trace_count % len(book.trace)] = {event, after}
	book.trace_count += 1
}

preview_content :: proc(book: ^Book) -> style.Scaffold_Content {
	story := book.preview.snapshot.story
	slots := core.Slots{.Top, .Status}
	if story == .Scaffold { slots += {.Navigation, .Inspector} }
	return {
		title = STORY_NAMES[story], status = "CNC component preview", slots = slots,
		user = book, controls = preview_controls, draw = preview_details,
	}
}

preview_controls :: proc(user: rawptr, out: ^[dynamic]core.Control, view: core.View,
	r: core.Rect, metrics: core.Style_Metrics, measure: core.Text_Measurer) {
	book := cast(^Book)user
	snapshot := book.preview.snapshot
	x, y, width := r.x + 20, r.y + 20, max(0, r.w - 40)
	switch snapshot.story {
	case .Button:
		if view != .Content { return }
		run := core.button_size(metrics.button, measure, "Run action")
		toggle := core.button_size(metrics.button, measure, "Toggle disabled")
		append(out, core.button(RUN_ACTION, "Run action", {x, y + 44, min(width, run.w), run.h}, snapshot.disabled))
		append(out, core.button(TOGGLE_ACTION, "Toggle disabled", {x, y + 56 + run.h, min(width, toggle.w), toggle.h}))
	case .Tabs:
		if view != .Content { return }
		items := [3]core.Tab_Item{{SCENE_TAB, "Scene", false}, {LOCKED_TAB, "Disabled", true}, {NOTES_TAB, "Notebook", false}}
		core.tabs(out, 200, snapshot.selection, items[:], {x, y, width, 65}, metrics.tab, measure)
	case .Scaffold:
		if view != .Navigation { return }
		for id, i in ([2]core.ID{DRAFT_CHAPTER, REVIEW_CHAPTER}) {
			label := "Draft" if id == DRAFT_CHAPTER else "Review"
			height := core.button_size(metrics.button, measure, label).h
			append(out, core.button(id, label, {x, y + 44 + f32(i) * (height + 6), width, height},
				selected = id == snapshot.selection))
		}
	}
}

preview_details :: proc(user: rawptr, canvas: ^ui.Canvas, view: core.View, r: core.Rect) {
	book := cast(^Book)user
	snapshot := book.preview.snapshot
	p := book.style.palette
	x, y, width := r.x + 20, r.y + 20, max(0, r.w - 40)
	buffer: [80]byte
	switch snapshot.story {
	case .Button:
		ui.text(canvas, fmt.bprintf(buffer[:], "Activations  %d", snapshot.count), x, y, 22, p.ink, width)
	case .Tabs:
		label := "Scene" if snapshot.selection == SCENE_TAB else "Notebook"
		ui.text(canvas, label, x, y + 72, 22, p.ink, width)
	case .Scaffold:
		switch view {
		case .Navigation:
			ui.text(canvas, "Sections", x, y, 20, p.ink, width)
		case .Content:
			label := "Draft" if snapshot.selection == DRAFT_CHAPTER else "Review"
			ui.text(canvas, label, x, y, 24, p.ink, width)
		case .Inspector:
			ui.text(canvas, "Details", x, y, 20, p.ink, width)
			ui.text(canvas, "Inspector slot", x, y + 45, 15, p.muted, width)
		}
	}
}

alternate_style :: proc() -> style.Style {
	return style.Style{
		metrics = {
			scaffold = core.DEFAULT_SCAFFOLD,
			button = {14, 7, 35, 15},
			tab = {15, 10, 48, 5, 16},
		},
		palette = {
			surface = {27, 38, 61, 255}, sidebar = {29, 47, 76, 255},
			work_area = {20, 29, 48, 255}, border = {63, 85, 117, 255},
			accent = {50, 76, 120, 255}, ink = {235, 243, 252, 255},
			muted = {172, 190, 215, 255}, shade = {0, 7, 24, 142}, focus = {118, 211, 245, 255},
		},
		painter = alternate_painter,
	}
}

alternate_painter :: proc(canvas: ^ui.Canvas, node: core.Control, visual: style.Visual_State, s: ^style.Style) {
	r, p := node.bounds, s.palette
	if visual.hovered || visual.selected || visual.pressed { ui.fill(canvas, r, p.accent) }
	ui.stroke_rect(canvas, r, 1, p.border)
	style.paint_label(canvas, node, visual, s)
	if visual.selected { ui.fill(canvas, {r.x + 4, r.y + r.h - 4, r.w - 8, 2}, p.focus) }
	if visual.focused { ui.stroke_rect(canvas, {r.x + 2, r.y + 2, r.w - 4, r.h - 4}, 2, p.focus) }
}
