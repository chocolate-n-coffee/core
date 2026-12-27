package cnc_ui

import "base:runtime"
import core "cnc:cnc_core"
import application "cnc:application"
import NS "vendor:darwin/AppKit"

Surface :: struct {
	app: Surface_App,
	window: ^NS.Window,
	canvas: Canvas,
	id: core.Window_ID,
	loop: ^Surface_Loop,
	dirty, closing, promoted: bool,
	buttons: core.Mouse_Buttons,
	burst: application.Redraw_Burst,
	ctx: runtime.Context,
}

foreign {
	objc_autoreleasePoolPush :: proc() -> rawptr ---
	objc_autoreleasePoolPop :: proc(token: rawptr) ---
	cnc_start :: proc() -> bool ---
	cnc_window :: proc(host: rawptr, receive: proc "c" (rawptr, ^Mac_Input) -> bool, title: cstring, w,h: i32, min_w,min_h: f32) -> ^NS.Window ---
	cnc_show :: proc(w: ^NS.Window) ---
	cnc_close :: proc(w: ^NS.Window) ---
	cnc_wait :: proc(ms: i32) ---
	cnc_flush_divider :: proc(w: ^NS.Window) ---
	cnc_wait_for_layout :: proc(w: ^NS.Window, waiting: bool) ---
	cnc_wake :: proc() ---
	cnc_now :: proc() -> u64 ---
	cnc_hz :: proc(w: ^NS.Window) -> f32 ---
	cnc_scale :: proc(w: ^NS.Window) -> f32 ---
	cnc_size :: proc(w: ^NS.Window, width,height: ^f32) ---
}

mac_window :: proc(host: ^Surface) -> ^NS.Window { return host.window }
surface_scale :: proc(host: ^Surface) -> f32 { return cnc_scale(host.window) }
surface_refresh_rate :: proc(host: ^Surface) -> f32 { return cnc_hz(host.window) }
ticks_ns :: proc() -> u64 { return cnc_now() }
ticks_ms :: proc() -> u64 { return ticks_ns()/1_000_000 }
wake_surface_loop :: proc(_: u32) -> bool { cnc_wake(); return true }

run_surfaces :: proc(apps: []Surface_App) -> bool {
	outer := objc_autoreleasePoolPush()
	defer objc_autoreleasePoolPop(outer)
	if len(apps) == 0 || surface_loop_running || !cnc_start() { return false }
	surface_loop_running = true
	defer surface_loop_running = false
	queue := new(Surface_Queue, runtime.heap_allocator())
	queue^ = {refs = 1, windows = make(map[core.Window_ID]bool, runtime.heap_allocator()),
		items = make([dynamic]Surface_Post, 0, 0, runtime.heap_allocator())}
	loop := Surface_Loop{queue = queue}
	defer {
		loop.stopping = true
		close_surface_queue(queue)
		for len(loop.windows)>0 { destroy_surface_at(&loop, len(loop.windows)-1) }
		delete(loop.windows)
		delete(loop.timers)
		release_surface_mailbox({queue = queue})
	}
	for spec in apps { if create_surface(&loop, spec) == nil { return false } }
	for {
		pool := objc_autoreleasePoolPush()
		defer if pool!=nil { objc_autoreleasePoolPop(pool) }
		drain_surface_posts(&loop)
		drain_surface_timer(&loop)
		for i := 0; i < len(loop.windows); {
			host := loop.windows[i]
			if host.closing { destroy_surface_at(&loop,i); continue }
			if host.dirty && !present_surface(host) { return false }
			i += 1
		}
		if len(loop.windows)==0 { return true }
		timeout := surface_timer_timeout(&loop)
		for host in loop.windows {
			if (host.dirty && !host.canvas.waiting) || host.closing { timeout = 0; break }
		}
		objc_autoreleasePoolPop(pool)
		pool = nil
		cnc_wait(timeout)
	}
}

@(private)
next_window_id: core.Window_ID

@(private)
create_surface :: proc(loop: ^Surface_Loop, spec: Surface_App) -> ^Surface {
	if spec.frame == nil || next_window_id == max(core.Window_ID) { return nil }
	next_window_id += 1
	host := new(Surface)
	host^ = {app = spec, id = next_window_id, loop = loop, dirty = true, ctx = context}
	host.window = cnc_window(host, receive_input, spec.title, spec.width if spec.width>0 else 1230,
		spec.height if spec.height>0 else 800, spec.minimum.w, spec.minimum.h)
	if host.window == nil || !init_canvas(&host.canvas, spec.secondary_font) {
		if host.window != nil { cnc_close(host.window) }
		free(host)
		return nil
	}
	append(&loop.windows,host)
	register_surface_mailbox(loop.queue,host.id)
	if spec.ready != nil { spec.ready(spec.user,host) }
	if !host.closing { cnc_show(host.window) }
	return host
}

@(private)
destroy_surface_at :: proc(loop: ^Surface_Loop, index: int) {
	host := loop.windows[index]
	ordered_remove(&loop.windows,index)
	host.closing = true
	unregister_surface_mailbox(loop.queue, host.id)
	discard_surface_timers(loop,host.id)
	if host.app.stopping != nil { host.app.stopping(host.app.user,host) }
	cnc_close(host.window)
	destroy_canvas(&host.canvas)
	free(host)
}

@(private)
present_surface :: proc(host: ^Surface) -> bool {
	host.dirty = false
	w,h: f32
	cnc_size(host.window,&w,&h)
	if w<=0 || h<=0 { return true }
	scale := surface_scale(host)
	spec := &host.app
	gpu := spec.gpu && (host.promoted || !spec.adaptive || spec.animated ||
		!application.snapshot_fits(i32(w),i32(h),i32(w*scale),i32(h*scale)) ||
		application.record_redraw(&host.burst,ticks_ms()))
	was_waiting := host.canvas.waiting
	if !begin_canvas(&host.canvas,host.window,w,h,scale,gpu,spec.animated) { return false }
	if host.canvas.waiting {
		if !was_waiting { cnc_wait_for_layout(host.window,true) }
		// Coalesce redraws until the worker wakes AppKit. Read the latest
		// state and viewport only when there is a drawable to paint.
		host.dirty = true
		host.promoted = true
		return true
	}
	host.promoted ||= host.canvas.metal
	if was_waiting { cnc_flush_divider(host.window) }
	spec.frame(spec.user,&host.canvas,{0,0,w,h})
	ok := cnc_finish(host.canvas.handle)
	if was_waiting && !host.closing { cnc_wait_for_layout(host.window,false) }
	return ok
}

foreign {
	cnc_unify :: proc(window: ^NS.Window) ---
	cnc_title_metrics :: proc(window: ^NS.Window, edge, height: ^f32) ---
	cnc_title_input :: proc(window: ^NS.Window, height: f32, rects: ^core.Rect, count: int) ---
}

enable_unified_titlebar :: proc(host: ^Surface) { cnc_unify(host.window) }

titlebar_metrics :: proc(host: ^Surface) -> (size: core.Size) {
	cnc_title_metrics(host.window, &size.w, &size.h)
	return
}

titlebar_input :: proc(host: ^Surface, height: f32, controls: []core.Control) {
	areas := make([dynamic]core.Rect, 0, 8, context.temp_allocator)
	defer delete(areas)
	for c in controls {
		if c.bounds.y >= height { continue }
		r := core.intersect(c.bounds, c.clip)
		if r.w > 0 && r.h > 0 && r.y < height { append(&areas, r) }
	}
	cnc_title_input(host.window, height, raw_data(areas[:]), len(areas))
}
