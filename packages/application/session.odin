package application

import "core:mem"
import "core:time"
import nav "cnc:domain/navigation"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"

@(private)
Scroll_State :: struct { offset: f32, frame: u64 }

Session :: struct($M: typeid) {
	ref: state.Ref(M),
	canvas: Canvas,
	services: Services,
	arena: mem.Dynamic_Arena,
	frame: Frame(M),
	navigation: nav.Navigation,
	sidebar: Sidebar_Runtime,
	titlebar_height: f32,
	scroll: map[core.ID]Scroll_State,
	edits: map[core.ID]^Field_State,
	input_field, drag_slider: core.ID,
	drag_x: f32,
	pointer_x, pointer_y: f32,
	pointer_valid: bool,
	modal_history: [dynamic]core.Interaction,
	observed: map[^Row_Interaction]bool,
	frame_number: u64,
	profile: Frame_Profile,
	retained, rows: Retained_Scene(M),
	clock: Clock,
}

init_session :: proc(session: ^Session($M), ref: state.Ref(M), preset: core.Preset, canvas: Canvas, services: Services) {
	session^ = {ref = ref, navigation = {scene = {preset = preset}}, canvas = canvas, services = services}
	mem.dynamic_arena_init(&session.arena)
	session.scroll = make(map[core.ID]Scroll_State)
}

destroy_session :: proc(session: ^Session($M)) {
	sweep_scene(&session.retained, true)
	sweep_scene(&session.rows, true)
	destroy_fields(&session.edits)
	delete(session.scroll)
	delete(session.modal_history)
	delete(session.observed)
	mem.dynamic_arena_destroy(&session.arena)
	session^ = {}
}

draw_session :: proc(session: ^Session($M), snapshot: $S, view: proc(S, ^Build_Context(M)) -> Widget(M),
	tokens: theme.Theme, viewport: core.Rect,
	present: proc(Surface_Node(M)) -> bool = nil,
	header: proc(S, ^Build_Context(M)) -> Widget(M) = nil, native_titlebar: core.Size = {}) {
	start := time.tick_now()
	mem.dynamic_arena_reset(&session.arena)
	session.frame_number += 1
	allocator := mem.dynamic_arena_allocator(&session.arena)
	ctx := Build_Context(M){allocator, viewport, tokens, session.clock, &session.retained}
	session.frame = {canvas = &session.canvas, allocator = allocator,
		nodes = make([dynamic]^View_Node(M), 0, 64, allocator),
		controls = make([dynamic]core.Control, 0, 32, allocator),
		by_id = make(map[core.ID]^View_Node(M), 32, allocator),
		sidebar = &session.sidebar, scroll = &session.scroll, edits = &session.edits, clock = session.clock, rows = &session.rows, sequence = session.frame_number}
	session.titlebar_height = 0
	if header != nil {
		// AppKit reports the occupied leading edge and title height in points.
		height := native_titlebar.h if native_titlebar.h > 0 else tokens.metrics.scaffold.top_height
		height = clamp(height, 0, viewport.h)
		session.titlebar_height = height
		left := clamp(native_titlebar.w, 0, viewport.w)
		bar := ctx
		bar.viewport = {viewport.x + left, viewport.y, viewport.w - left, height}
		ctx.viewport.y += height
		ctx.viewport.h -= height
		if bar.viewport.w > 0 && height > 0 {
			palette := new(theme.Theme, allocator)
			palette^ = tokens
			add_region(&session.frame, header(snapshot, &bar), palette, bar.viewport, .Chrome, 7)
		}
	}
	root := view(snapshot, &ctx)
	build_frame(&session.frame, &ctx, root, session.navigation.scene)
	frame := &session.frame
	if !frame.has_sidebar { session.sidebar.animating,session.sidebar.dragging,session.sidebar.pending = false,false,false }
	sync_workspace(session,root)
	sync_field_focus(session)
	layout := time.tick_since(start)
	if present == nil {
		paint_frame(&session.frame, viewport, tokens, session.navigation.scene.interaction)
	} else {
		present_nodes(session, present)
	}
	session.profile = {session.frame_number, len(frame.nodes), len(frame.controls),
		session.retained.hits, session.retained.misses, frame.layout_reused, frame.paint_reused, session.rows.hits, session.rows.recycled,
		layout, time.tick_since(start) - layout}
	sweep_scene(&session.retained)
	sweep_scene(&session.rows, recycle = true)
	// A short grace period preserves offsets while a drawer is closed or replaced.
	if session.frame_number % 120 == 0 {
		stale := make([dynamic]core.ID, 0, 8, allocator)
		for id, entry in session.scroll {
			if id != session.sidebar.scroll && session.frame_number - entry.frame > 120 && id not_in session.frame.by_id { append(&stale, id) }
		}
		for id in stale { delete_key(&session.scroll, id) }
		clear(&stale)
		for id, entry in session.edits {
			if session.frame_number - entry.frame > 120 && id != session.input_field { append(&stale, id) }
		}
		for id in stale { release_field(&session.edits, id) }
	}
}

input_session :: proc(session: ^Session($M), input: core.Input) -> bool {
	frame := &session.frame
	if input.kind==.Key {
		n := frame.by_id[session.navigation.scene.interaction.focused]
		if input.repeat && input.key==.Enter && n!=nil && n.widget.suggestions!=nil { return true }
		if suggestion_key(session,n,input.key) { return true }
	}
	moved := false
	if input.kind==.Move || input.kind==.Down || input.kind==.Up || input.kind==.Leave {
		session.pointer_x,session.pointer_y = input.x,input.y
		session.pointer_valid = input.kind!=.Leave
		if len(session.observed)>0 {
			for n in frame.nodes[max(0,frame.modal_layer):] {
				if h:=n.widget.row_interaction; h!=nil && h.hovered != (session.pointer_valid && core.contains(n.layout.clip,input.x,input.y)) {
					moved=true
					break
				}
			}
		}
	}
	if frame.modal {
		outside := input.kind == .Down && !core.contains(frame.modal_bounds, input.x, input.y)
		escape := input.kind == .Key && input.key == .Escape
		if outside || escape {
			if message, present := frame.modal_dismiss.?; present { return state.send(session.ref, message) }
			return false
		}
	}
	if dismiss, open := frame.popup_dismiss.?; open {
		outside := input.kind == .Down && !core.contains(frame.popup_bounds, input.x, input.y) &&
			!core.contains(frame.popup_anchor, input.x, input.y)
		if outside || (input.kind == .Key && input.key == .Escape) { return state.send(session.ref, dismiss) }
	}
	if input.kind == .Wheel && scroll_at(frame, &session.scroll, input) { return true }
	if input.kind == .Key && scroll_key(frame, &session.scroll, session.navigation.scene.interaction.focused, input.key) { return true }
	pressed := frame.by_id[session.navigation.scene.interaction.pressed]
	changed, activation := nav.dispatch(&session.navigation, frame.controls[:], frame.scaffold, &frame.shell, input)
	if input.kind == .Up && pressed != nil && pressed.widget.on_reorder != nil && !pressed.widget.disabled {
		target := frame.by_id[core.hit(frame.controls[:],input.x,input.y).id]
		if target != nil && target != pressed && target.parent == pressed.parent && target.widget.on_reorder != nil && !target.widget.disabled {
			return state.send(session.ref,pressed.widget.on_reorder(pressed.widget.drag_index,target.widget.drag_index))
		}
	}
	if event, ok := activation.?; ok {
		if event.id == SIDE_TOGGLE || event.id == SIDE_COLLAPSE { return sidebar_change(session,event.id) }
		node := frame.by_id[event.id]
		if node == nil { return changed }
		if node.widget.close_drawer && session.navigation.scene.drawer != .None {
			core.close_drawer(&session.navigation.scene)
			changed = true
		}
		if message, present := node.widget.on_press.?; present { return state.send(session.ref, message) }
	}
	return changed || moved
}

@(private)
scroll_at :: proc(frame: ^Frame($M), offsets: ^map[core.ID]Scroll_State, input: core.Input) -> bool {
	for i := len(frame.nodes) - 1; i >= max(0, frame.modal_layer); i -= 1 {
		node := frame.nodes[i]
		if !node.layout.box.scroll || !core.contains(node.layout.clip, input.x, input.y) { continue }
		if !frame.modal && frame.shell.drawer != .None && node.zone != core.view_zone(core.drawer_view(frame.shell.drawer)) { continue }
		next := clamp(node.layout.offset + input.wheel, 0, node.layout.scroll_limit)
		if next == node.layout.offset { continue }
		offsets^[node.id] = {next, frame.sequence}
		return true
	}
	return false
}

@(private)
scroll_key :: proc(frame: ^Frame($M), offsets: ^map[core.ID]Scroll_State, focus: core.ID, key: core.Key) -> bool {
	if key != .Page_Up && key != .Page_Down && key != .Home && key != .End { return false }
	control := frame.by_id[focus]
	if control != nil {
		if control.widget.kind == .Text_Field { return false }
		if key == .Home || key == .End {
			if active, found := core.lookup(frame.controls[:], focus); found && core.grouped(active.role) { return false }
		}
	}
	zone := .Content if frame.shell.drawer == .None else core.view_zone(core.drawer_view(frame.shell.drawer))
	for node in frame.nodes[max(0, frame.modal_layer):] {
		if (!frame.modal && node.zone != zone) || node.layout.scroll_limit <= 0 { continue }
		page := max(1, node.layout.bounds.h - 24)
		next := node.layout.offset
		#partial switch key {
		case .Page_Up: next -= page
		case .Page_Down: next += page
		case .Home: next = 0
		case .End: next = node.layout.scroll_limit
		}
		next = clamp(next, 0, node.layout.scroll_limit)
		if next != node.layout.offset {
			offsets^[node.id] = {next, frame.sequence}
			return true
		}
	}
	return false
}
