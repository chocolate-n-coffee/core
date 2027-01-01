package cnc_ui

import "base:runtime"
import core "cnc:cnc_core"
import rendering "cnc:domain/rendering"
import "core:math"
import NS "vendor:darwin/AppKit"

Surface :: struct {
	app: Surface_App,
	window: ^NS.Window,
	canvas: Canvas,
	id: core.Window_ID,
	loop: ^Surface_Loop,
	using schedule: rendering.Schedule,
	shown: bool,
	buttons: core.Mouse_Buttons,
	ctx: runtime.Context,
}

foreign {
	objc_autoreleasePoolPush :: proc() -> rawptr ---
	objc_autoreleasePoolPop :: proc(token: rawptr) ---
	cnc_start :: proc() -> bool ---
	cnc_window :: proc(host: rawptr, receive: proc "c" (rawptr, ^Mac_Input) -> bool, title: cstring, w,h: i32, min_w,min_h: f32) -> ^NS.Window ---
	cnc_show :: proc(w: ^NS.Window) ---
	cnc_close :: proc(w: ^NS.Window) ---
	cnc_prepare_drawable :: proc(canvas: rawptr) ---
	cnc_wait_ns :: proc(ns: i64) ---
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
			if host.dirty && !host.occluded && !present_surface(host) { return false }
			i += 1
		}
		if len(loop.windows)==0 { return true }
		objc_autoreleasePoolPop(pool)
		pool = nil
		timeout := i64(surface_timer_timeout(&loop))*1_000_000
		now := ticks_ns()
		for host in loop.windows {
			if host.closing { timeout = 0; break }
			if !host.dirty || host.occluded { continue }
			delay := i64(max(host.wake_ns,now)-now)
			if timeout < 0 || delay < timeout { timeout = delay }
		}
		cnc_wait_ns(timeout)
	}
}

@(private)
next_window_id: core.Window_ID

@(private)
create_surface :: proc(loop: ^Surface_Loop, spec: Surface_App) -> ^Surface {
	if spec.frame == nil || next_window_id == max(core.Window_ID) { return nil }
	next_window_id += 1
	host := new(Surface)
	host^ = {app = spec, id = next_window_id, loop = loop, schedule = {dirty = true}, ctx = context}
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
show_surface_once :: proc(host: ^Surface) {
	if host.shown || host.closing { return }
	host.shown = true
	cnc_show(host.window)
}

@(private)
present_surface :: proc(host: ^Surface) -> bool {
	// Coalesce bursts at the display cadence. Other windows, posts and
	// timers keep running while this window waits for its next deadline.
	now := ticks_ns()
	switch rendering.poll(&host.schedule,now) {
	case .Sleep: return true
	case .Prefetch:
		cnc_wait_for_layout(host.window,true)
		cnc_prepare_drawable(host.canvas.handle)
		return true
	case .Begin:
	}
	w,h: f32
	cnc_size(host.window,&w,&h)
	if w<=0 || h<=0 {
		if rendering.resume(&host.schedule) { cnc_wait_for_layout(host.window,false) }
		host.canvas.waiting = false
		show_surface_once(host)
		return true
	}
	scale := surface_scale(host)
	spec := &host.app
	gpu := host.promoted || rendering.use_gpu(&host.policy,ticks_ms(),spec.animated,
		i32(math.ceil(w)),i32(math.ceil(h)),i32(math.ceil(w*scale)),i32(math.ceil(h*scale)))
	// Metal needs a visible layer for drawable acquisition. Small windows
	// can attach their first snapshot before AppKit orders them on screen.
	if gpu { show_surface_once(host) }
	period := u64(1e9/clamp(surface_refresh_rate(host),1,360))
	// A dense frame that already used half a period to build can take
	// several periods to rasterize on the CPU. Allow more GPU time there.
	expired := rendering.allow_snapshot(&host.schedule,now)
	if !begin_canvas(&host.canvas,host.window,w,h,scale,gpu,spec.animated,expired) { return false }
	if host.canvas.waiting {
		if rendering.pending(&host.schedule,ticks_ns(),period) { cnc_wait_for_layout(host.window,true) }
		return true
	}
	deferred := rendering.acquired(&host.schedule,now,period,host.canvas.metal)
	if deferred { cnc_flush_divider(host.window) }
	build_start := ticks_ns()
	spec.frame(spec.user,&host.canvas,{0,0,w,h})
	host.expensive_frame = host.promoted && ticks_ns()-build_start >= period/2 &&
	                       canvas_batch_count(&host.canvas) >= 500
	// Count the clipped command list, including retained spans, in O(1).
	// Time only snapshot rasterization, excluding application callbacks.
	start := ticks_ns() if !host.promoted else 0
	ok := cnc_finish(host.canvas.handle)
	if ok && !host.promoted {
		elapsed := ticks_ns()-start
		rendering.observe(&host.policy, {
			commands=canvas_batch_count(&host.canvas), raster_ns=elapsed,
			refresh_hz=surface_refresh_rate(host),
		},ticks_ms())
	}
	if ok { show_surface_once(host) }
	if deferred && !host.closing { cnc_wait_for_layout(host.window,false) }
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

// Route outside clicks to the overlay's dismissal handler.
capture_titlebar :: proc(host: ^Surface, width, height: f32) {
	area := core.Rect{0, 0, width, height}
	cnc_title_input(host.window, height, &area, 1)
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
