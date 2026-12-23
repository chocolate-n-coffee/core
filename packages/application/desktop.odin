package application

import "core:math"
import "core:mem"
import "core:strings"
import "core:time"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Frame_Profile :: struct {
	frame: u64,
	nodes, controls: int,
	retained_hits, retained_misses: int,
	layout_reused, paint_reused: int,
	rows_reused, rows_recycled: int,
	layout_ns, paint_ns: time.Duration,
}

Clock :: struct { now_ms: u64, reduced_motion: bool }
Curve :: enum { Linear, Smooth, Spring }

transition :: proc(clock: Clock, start, duration: u64, from, to: f32, curve := Curve.Smooth) -> f32 {
	if clock.reduced_motion || duration == 0 { return to }
	if clock.now_ms <= start { return from }
	elapsed := clock.now_ms - start
	if elapsed >= duration { return to }
	t := f32(elapsed) / f32(duration)
	switch curve {
	case .Linear:
	case .Smooth: t = t*t*(3 - 2*t)
	case .Spring: t = 1 - math.exp(-7*t) * (math.cos(11*t) + (f32(7)/11)*math.sin(11*t))
	}
	return from + (to-from)*t
}

Paint :: #type proc(^Canvas, core.Rect, ^theme.Theme, rawptr)

custom_canvas :: proc(ctx: ^Build_Context($M), paint: Paint, data: rawptr = nil) -> Widget(M) {
	return {kind = .Container, paint = paint, item_data = data,
		box = {width = core.grow(), height = core.grow(), clip = true}}
}

Command :: struct($M: typeid) {
	title: string,
	message: M,
	keycode: u32,
	modifiers: core.Modifiers,
	scope: core.ID,
	disabled: bool,
}

shortcut :: proc(commands: []Command($M), event: core.Native_Event, scope: core.ID = 0) -> Maybe(M) {
	if event.kind != .Key_Down || event.repeat || event.keycode == 0 { return nil }
	mods := event.modifiers - {.Caps_Lock, .Num_Lock}
	for requested in ([2]core.ID{scope, 0}) {
		for cmd in commands {
			if !cmd.disabled && cmd.scope == requested && cmd.keycode == event.keycode && cmd.modifiers == mods {
				return cmd.message
			}
		}
	}
	return nil
}

search_commands :: proc(ctx: ^Build_Context($M), trigger: Widget(M), commands: []Command(M),
	query: string, change: proc(string) -> M, open: bool, dismiss: M, scope: core.ID = 0) -> Widget(M) {
	if !open { return trigger }
	items := make([dynamic]Widget(M), 0, len(commands)+1, ctx.allocator)
	append(&items, text_field(ctx, query, change, placeholder = "Search commands"))
	needle := strings.to_lower(query, ctx.allocator)
	for cmd in commands {
		if cmd.scope != 0 && cmd.scope != scope { continue }
		if !strings.contains(strings.to_lower(cmd.title, ctx.allocator), needle) { continue }
		append(&items, button(ctx, cmd.title, cmd.message, disabled = cmd.disabled, variant = .Ghost))
	}
	return dialog(ctx, trigger, card(ctx, items[:]), true, dismiss)
}

// Label strings and the slice borrow the frame arena until the next draw.
Semantic_Node :: struct {
	id, parent: core.ID,
	kind: Kind,
	label, source: string,
	bounds, clip: core.Rect,
	enabled, focused, selected, actionable: bool,
}

inspect :: proc(session: ^Session($M), allocator: mem.Allocator = {}) -> []Semantic_Node {
	f := &session.frame
	if len(f.nodes) == 0 { return nil }
	nodes := make([]Semantic_Node, len(f.nodes), f.allocator if allocator.procedure == nil else allocator)
	for n, i in f.nodes {
		w := n.widget
		label := w.placeholder if w.kind == .Text_Field else w.label
		parent := n.parent.id if n.parent != nil else core.ID(0)
		enabled := n.interactive && !w.disabled && (!f.modal || i >= f.modal_layer)
		nodes[i] = {n.id, parent, w.kind, label, w.source, n.layout.bounds, n.layout.clip,
			enabled, session.navigation.scene.interaction.focused == n.id, w.selected,
			enabled && f.by_id[n.id] == n && !w.box.scroll}
	}
	return nodes
}

click :: proc(session: ^Session($M), id: core.ID) -> bool {
	for c in session.frame.controls {
		if c.id != id || c.disabled { continue }
		x := (max(c.bounds.x,c.clip.x) + min(c.bounds.x+c.bounds.w,c.clip.x+c.clip.w))/2
		y := (max(c.bounds.y,c.clip.y) + min(c.bounds.y+c.bounds.h,c.clip.y+c.clip.h))/2
		if core.hit(session.frame.controls[:],x,y).id != id { return false }
		if !native_session(session, {kind = .Pointer_Down, button = .Left, x = x, y = y}) {
			_ = input_session(session, {kind = .Down, x = x, y = y})
		}
		if !native_session(session, {kind = .Pointer_Up, button = .Left, x = x, y = y}) {
			_ = input_session(session, {kind = .Up, x = x, y = y})
		}
		return true
	}
	return false
}
