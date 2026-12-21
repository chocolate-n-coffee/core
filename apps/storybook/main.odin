package main

import "core:fmt"
import "core:os"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import style "cnc:cnc_style"
import ui "cnc:cnc_ui"

STOCK :: core.ID(10)
INDIGO :: core.ID(11)
WIDTH_FIRST :: core.ID(20)
FOCUS_PREVIEW :: core.ID(30)
RESET :: core.ID(31)
WIDTHS := [3]f32{520, 760, 1024}
WIDTH_LABELS := [3]string{"520", "760", "1024"}
ROW_H :: 32

Book :: struct {
	runtime: state.Runtime,
	catalog: state.Actor(Story, Catalog_Event, Catalog_Command),
	preview: state.Actor(Preview_Snapshot, core.Scene_Event, Preview_Command),
	frame: style.Frame,
	style: style.Style,
	chrome: [dynamic]core.Control,
	chrome_state: core.Interaction,
	width_index: int,
	indigo, preview_focus, preview_capture, preview_hover: bool,
	preview_bounds, inspector: core.Rect,
	trace: [64]Trace,
	trace_count, log_offset: int,
}

main :: proc() {
	if len(os.args) > 1 && os.args[1] == "--catalog" {
		if !run_catalog() { os.exit(1) }
		return
	}
	book := Book{style = style.DEFAULT, width_index = 2}
	defer delete(book.chrome)
	defer style.destroy_frame(&book.frame)
	defer state.shutdown(&book.runtime)
	root := state.start(&book.runtime, &book.catalog, Story.Button, {catalog_transition, restart_preview, &book})
	_ = state.send(root, Catalog_Event{.Button})
	if !ui.run_surface({
		title = "CNC Storybook", width = 1430, height = 850, minimum = {600, 460},
		gpu = true, user = &book, frame = render, input = handle_input,
	}) { os.exit(1) }
}

render :: proc(user: rawptr, canvas: ^ui.Canvas, viewport: core.Rect) {
	book := cast(^Book)user
	p := style.DEFAULT.palette
	ui.fill(canvas, viewport, p.work_area)
	header := arrange_chrome(book, canvas, viewport)
	ui.fill(canvas, {viewport.x, viewport.y, viewport.w, header}, p.surface)
	ui.text(canvas, "CNC Storybook", viewport.x + 18, viewport.y + 18, 29, p.ink, viewport.w - 36)
	chrome_visual := book.chrome_state
	if book.preview_focus { chrome_visual.focused = 0 }
	for node in book.chrome { style.paint_control(canvas, node, chrome_visual, &chrome_style) }
	ui.fill(canvas, {viewport.x, viewport.y + header - 1, viewport.w, 1}, p.border)

	room := core.Rect{viewport.x + 16, viewport.y + header + 16, viewport.w - 32, viewport.h - header - 32}
	preview_area := room
	if viewport.w >= 1050 {
		preview_area.w -= 302
		book.inspector = {room.x + room.w - 286, room.y, 286, room.h}
	} else {
		inspector_height := min(238, room.h * 0.43)
		preview_area.h -= inspector_height + 12
		book.inspector = {room.x, room.y + room.h - inspector_height, room.w, inspector_height}
	}
	w := max(0, min(WIDTHS[book.width_index], preview_area.w))
	book.preview_bounds = {preview_area.x + (preview_area.w - w) / 2,
		preview_area.y + 28, w, max(0, preview_area.h - 28)}
	buffer: [90]byte
	label := fmt.bprintf(buffer[:], "%s  /  %.0f logical units", STORY_NAMES[book.catalog.snapshot], w)
	ui.text(canvas, label, book.preview_bounds.x, preview_area.y + 4, 15, p.muted, w)
	content := preview_content(book)
	before := book.preview.snapshot.scene
	next := style.arrange(&book.frame, canvas, book.preview_bounds, before, &book.style, content)
	if before != next {
		_ = state.send(book.preview.ref, core.Scene_Event{kind = .Reflow, reflow = next})
	}
	preview_visual := book.preview.snapshot.scene
	if !book.preview_focus { preview_visual.interaction.focused = 0 }
	style.paint(&book.frame, canvas, preview_visual, &book.style, content)
	ui.stroke_rect(canvas, book.preview_bounds, 1, p.border)
	draw_inspector(book, canvas)
}

chrome_style := style.DEFAULT

arrange_chrome :: proc(book: ^Book, canvas: ^ui.Canvas, viewport: core.Rect) -> f32 {
	clear(&book.chrome)
	x, y := viewport.x + 18, viewport.y + 59
	for story in Story {
		add_chrome(book, canvas, viewport, &x, &y, 1 + core.ID(story), STORY_NAMES[story], story == book.catalog.snapshot)
	}
	x += 10
	add_chrome(book, canvas, viewport, &x, &y, STOCK, "Stock", !book.indigo)
	add_chrome(book, canvas, viewport, &x, &y, INDIGO, "Indigo", book.indigo)
	x += 10
	for label, i in WIDTH_LABELS {
		add_chrome(book, canvas, viewport, &x, &y, WIDTH_FIRST + core.ID(i), label, i == book.width_index)
	}
	x += 10
	add_chrome(book, canvas, viewport, &x, &y, FOCUS_PREVIEW, "Focus preview", book.preview_focus)
	add_chrome(book, canvas, viewport, &x, &y, RESET, "Reset story", false)
	return y - viewport.y + 44
}

add_chrome :: proc(book: ^Book, canvas: ^ui.Canvas, viewport: core.Rect, x, y: ^f32,
	id: core.ID, label: string, selected: bool) {
	s := core.button_size(chrome_style.metrics.button, style.text_measurer(canvas), label)
	if x^ + s.w > viewport.x + viewport.w - 16 {
		x^, y^ = viewport.x + 18, y^ + 36
	}
	append(&book.chrome, core.button(id, label, {x^, y^, s.w, s.h}, selected = selected))
	x^ += s.w + 5
}

draw_inspector :: proc(book: ^Book, canvas: ^ui.Canvas) {
	p := chrome_style.palette
	r := book.inspector
	if r.h <= 0 { return }
	ui.fill(canvas, r, p.surface)
	ui.stroke_rect(canvas, r, 1, p.border)
	ui.set_clip(canvas, r)
	defer ui.clear_clip(canvas)
	x, w := r.x + 14, r.w - 28
	buffer: [160]byte
	ui.text(canvas, "State inspector", x, r.y + 13, 21, p.ink, w)
	ui.text(canvas, fmt.bprintf(buffer[:], "Actor %d", book.preview.ref.id), x, r.y + 43, 13, p.muted, w)
	ui.text(canvas, snapshot_label(buffer[:], book.preview.snapshot), x, r.y + 65, 14, p.ink, w)
	ui.text(canvas, fmt.bprintf(buffer[:], "Focus  %s", control_label(book.preview.snapshot.scene.interaction.focused)),
		x, r.y + 86, 13, p.muted, w)
	ui.fill(canvas, {x, r.y + 109, w, 1}, p.border)
	ui.text(canvas, "Event history", x, r.y + 121, 15, p.ink, w)
	first := max(0, book.trace_count - len(book.trace))
	index := book.trace_count - 1 - book.log_offset
	y := r.y + 146
	for index >= first && y < r.y + r.h - 3 {
		entry := &book.trace[index % len(book.trace)]
		event := entry.event
		label := fmt.bprintf(buffer[:], "%d  %v", index + 1, event.kind)
		if event.kind == .Widget {
			label = fmt.bprintf(buffer[:], "%d  %v  %s%s", index + 1, event.widget.kind,
				control_label(event.widget.target), "  (disabled)" if event.widget.disabled else "")
		}
		ui.text(canvas, label, x, y, 13, p.ink, w)
		summary_text: [90]byte
		summary := snapshot_label(summary_text[:], entry.snapshot)
		ui.text(canvas, fmt.bprintf(buffer[:], "%s  /  Focus %s", summary,
			control_label(entry.snapshot.scene.interaction.focused)), x + 12, y + 15, 12, p.muted, w - 12)
		index -= 1
		y += ROW_H
	}
}

control_label :: proc(id: core.ID) -> string {
	if id >= core.PRESET_FIRST && id < core.PRESET_FIRST + 3 {
		return style.PRESET_LABELS[core.Preset(id - core.PRESET_FIRST)]
	}
	switch id {
	case RUN_ACTION: return "Run action"
	case TOGGLE_ACTION: return "Toggle disabled"
	case SCENE_TAB: return "Scene"
	case NOTES_TAB: return "Notebook"
	case LOCKED_TAB: return "Disabled tab"
	case DRAFT_CHAPTER: return "Draft"
	case REVIEW_CHAPTER: return "Review"
	case core.NAV_TRIGGER: return "Nav"
	case core.INSPECTOR_TRIGGER: return "Details"
	}
	return "None"
}

snapshot_label :: proc(buffer: []byte, s: Preview_Snapshot) -> string {
	switch s.story {
	case .Button: return fmt.bprintf(buffer, "Activations %d   Disabled %v", s.count, s.disabled)
	case .Tabs: return fmt.bprintf(buffer, "Selected %s", "Notebook" if s.selection == NOTES_TAB else "Scene")
	case .Scaffold:
		return fmt.bprintf(buffer, "%s  /  %v  /  %s", style.PRESET_LABELS[s.scene.preset],
			s.scene.drawer, "Review" if s.selection == REVIEW_CHAPTER else "Draft")
	}
	return ""
}

handle_input :: proc(user: rawptr, event: core.Input) -> bool {
	book := cast(^Book)user
	inside := core.contains(book.preview_bounds, event.x, event.y)
	if event.kind == .Wheel && core.contains(book.inspector, event.x, event.y) {
		count := min(book.trace_count, len(book.trace))
		delta := -1 if event.wheel > 0 else 1
		book.log_offset = clamp(book.log_offset + delta, 0, max(0, count - 1))
		return true
	}
	use_preview := false
	switch event.kind {
	case .Key:
		use_preview = book.preview_focus
		if event.key == .Escape && book.preview_focus && book.preview.snapshot.scene.drawer == .None {
			book.preview_focus = false
			book.chrome_state.focused = FOCUS_PREVIEW
			return true
		}
	case .Down:
		book.preview_focus, book.preview_capture = inside, inside
		use_preview = inside
	case .Up:
		use_preview = book.preview_capture || inside
		book.preview_capture = false
		if use_preview { book.chrome_state.pressed = 0 }
	case .Move, .Wheel: use_preview = inside
	case .Leave:
		book.preview_capture, book.preview_hover = false, false
		book.chrome_state.hovered, book.chrome_state.pressed = 0, 0
		send_preview(book, event)
		return true
	}
	changed := false
	if event.kind == .Move {
		if book.preview_hover && !inside {
			changed = send_preview(book, {kind = .Leave})
		}
		book.preview_hover = inside
	}
	if use_preview {
		book.chrome_state.hovered = 0
		return send_preview(book, event) || event.kind == .Down || changed
	}
	if next, accepted := core.route(book.chrome[:], book.chrome_state, event).?; accepted {
		action: core.ID
		book.chrome_state, action = core.transition(book.chrome_state, next)
		switch action {
		case 1, 2, 3: _ = state.send(book.catalog.ref, Catalog_Event{Story(action - 1)})
		case STOCK, INDIGO:
			book.indigo = action == INDIGO
			book.style = alternate_style() if book.indigo else style.DEFAULT
		case WIDTH_FIRST, WIDTH_FIRST + 1, WIDTH_FIRST + 2:
			book.width_index = int(action - WIDTH_FIRST)
		case FOCUS_PREVIEW: book.preview_focus = true
		case RESET: _ = state.send(book.catalog.ref, Catalog_Event{book.catalog.snapshot})
		}
		return true
	}
	return changed
}

send_preview :: proc(book: ^Book, event: core.Input) -> bool {
	if action, accepted := style.input(&book.frame, book.preview.snapshot.scene, event).?; accepted {
		if book.log_offset > 0 { book.log_offset = min(book.log_offset + 1, len(book.trace) - 1) }
		return state.send(book.preview.ref, action)
	}
	return false
}
