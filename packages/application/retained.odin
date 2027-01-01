package application

import "core:mem"
import "core:slice"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Retained_Scene :: struct($M: typeid) {
	entries: map[core.ID]^Retained_Entry(M),
	hits, misses, recycled: int,
	spares: [dynamic]^Retained_Entry(M),
}

Retained_Entry :: struct($M: typeid) {
	arena: mem.Dynamic_Arena,
	root: Widget(M),
	dependencies: []u64,
	builder: rawptr,
	viewport: core.Rect,
	theme: theme.Theme,
	reduced_motion, used: bool,
}

// Dependencies are ordered values or revisions. Build immutable children with
// the supplied allocator. Any borrowed data must live until invalidation.
retained :: proc(ctx: ^Build_Context($M), key: core.ID, dependencies: []u64, snapshot: $S,
	build: proc(S, ^Build_Context(M)) -> Widget(M)) -> Widget(M) {
	scene := ctx.scene
	if scene == nil || key == 0 { return build(snapshot, ctx) }
	entry := scene.entries[key]
	if entry == nil {
		if len(scene.spares) > 0 {
			entry = pop(&scene.spares)
			scene.recycled += 1
		} else {
			entry = new(Retained_Entry(M))
			mem.dynamic_arena_init(&entry.arena)
		}
		scene.entries[key] = entry
	} else if entry.used {
		// Never reset storage already referenced by this frame.
		scene.misses += 1
		return build(snapshot, ctx)
	} else if entry.builder == rawptr(build) && entry.viewport == ctx.viewport &&
	          entry.theme == ctx.theme && entry.reduced_motion == ctx.clock.reduced_motion &&
	          slice.equal(entry.dependencies, dependencies) {
		entry.used = true
		scene.hits += 1
		return entry.root
	}
	scene.misses += 1
	entry.used = true
	mem.dynamic_arena_reset(&entry.arena)
	child := ctx^
	child.scene = nil // Nested builders share their parent's lifetime.
	child.allocator = mem.dynamic_arena_allocator(&entry.arena)
	entry.dependencies = slice.clone(dependencies, child.allocator)
	entry.builder = rawptr(build)
	entry.viewport, entry.theme = ctx.viewport, ctx.theme
	entry.reduced_motion = ctx.clock.reduced_motion
	entry.root = build(snapshot, &child)
	if len(entry.root.children) > 0 {
		cache := new(Subtree_Cache, child.allocator)
		cache.children = cache_children(entry.root, child.allocator)
		entry.root.retention = cache
	}
	return entry.root
}

@(private)
sweep_scene :: proc(scene: ^Retained_Scene($M), destroy := false, recycle := false) {
	for key, entry in scene.entries {
		if entry.used && !destroy {
			entry.used = false
			continue
		}
		delete_key(&scene.entries, key)
		if recycle && !destroy && len(scene.spares) < 16 {
			append(&scene.spares, entry)
		} else {
			mem.dynamic_arena_destroy(&entry.arena)
			free(entry)
		}
	}
	if destroy {
		for entry in scene.spares { mem.dynamic_arena_destroy(&entry.arena); free(entry) }
		delete(scene.spares)
		delete(scene.entries)
	}
	scene.recycled = 0
	scene.hits, scene.misses = 0, 0
}

// Only values survive the frame arena reset. Rebuild control bindings and
// parent links every draw, even when geometry can be restored.
Subtree_Cache :: struct {
	children: []Node_Cache,
	theme: theme.Theme,
	scale: f32,
	sequence: u64,
}

Node_Cache :: struct {
	// A tile may have been built before this particular row became visible.
	measured: bool,
	scale: f32,
	interactive: bool,
	children: []Node_Cache,
	preferred: core.Size,
	bounds, clip, inherited_clip: core.Rect,
	offset, scroll_limit: f32,
	interaction: [3]bool,
	span: core.Paint_Span,
}

@(private)
cache_children :: proc(widget: Widget($M), allocator: mem.Allocator) -> []Node_Cache {
	children := widget.children
	if widget.kind == .Overlay && len(children) == 2 { children = children[:1] }
	result := make([]Node_Cache, len(children), allocator)
	for child, i in children { result[i].children = cache_children(child, allocator) }
	return result
}
