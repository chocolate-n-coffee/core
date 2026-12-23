package cnc_ui

import "base:runtime"
import "core:c"
import "core:math"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

Surface_App :: struct {
	title: cstring,
	secondary_font: []byte,
	width, height: c.int,
	minimum: core.Size,
	user: rawptr,
	frame: proc(user: rawptr, canvas: ^Canvas, viewport: Rect),
	input: proc(user: rawptr, event: core.Input) -> bool,
	gpu: bool,
	adaptive, animated: bool,
	// Return true to handle the event and request a redraw. False allows
	// a matching legacy input or the default action on Close_Requested.
	native: proc(user: rawptr, host: ^Surface, event: Native_Event) -> bool,
	ready: proc(user: rawptr, host: ^Surface),
	// Called on the UI thread with the window still alive. Work delivery
	// for this window ends before stopping is called.
	stopping: proc(user: rawptr, host: ^Surface),
}

Surface :: struct {
	app: Surface_App,
	window: ^sdl.Window,
	canvas: Canvas,
	id: core.Window_ID,
	loop: ^Surface_Loop,
	renderer: ^sdl.Renderer,
	painting, dirty, closing: bool,
	light: Light_Surface,
	ime_area: Maybe(Rect),
	drag_region: Rect,
	ime_cursor: f32,
	buttons: core.Mouse_Buttons,
}

@(private)
Surface_Loop :: struct {
	windows: [dynamic]^Surface,
	queue: ^Surface_Queue,
	timers: [dynamic]Surface_Timer,
	next_timer: Surface_Timer_ID,
	busy, stopping: bool,
}

@(private)
surface_loop_running: bool

run_surface :: proc(app: Surface_App) -> bool {
	return run_surfaces({app})
}

// Runs the windows together on the SDL main thread until the last window
// closes or the application receives a quit event.
run_surfaces :: proc(apps: []Surface_App) -> bool {
	if len(apps) == 0 || surface_loop_running { return false }
	when ODIN_OS == .Darwin {
		if !sdl.IsMainThread() { return false }
	}
	surface_loop_running = true
	defer surface_loop_running = false
	sdl.SetHint(sdl.HINT_IME_IMPLEMENTED_UI, "composition")
	// The host handles closing the final window so it can honor a close veto.
	sdl.SetHint(sdl.HINT_QUIT_ON_LAST_WINDOW_CLOSE, "0")
	if !sdl.Init(sdl.INIT_VIDEO) { return sdl_error("Initialize video") }
	defer sdl.Quit()

	wake_event := sdl.RegisterEvents(1)
	if wake_event == 0 || wake_event == max(u32) { return sdl_error("Register surface wake event") }
	queue := new(Surface_Queue, runtime.heap_allocator())
	queue^ = {wake_event = sdl.EventType(wake_event), refs = 1,
		windows = make(map[core.Window_ID]bool, runtime.heap_allocator()),
		items = make([dynamic]Surface_Post, 0, 0, runtime.heap_allocator())}
	loop := Surface_Loop{queue = queue, busy = true}
	defer {
		loop.stopping = true
		close_surface_queue(queue)
		for len(loop.windows) > 0 { destroy_surface_at(&loop, len(loop.windows) - 1) }
		delete(loop.windows)
		delete(loop.timers)
		release_surface_mailbox({queue = queue})
	}

	for app in apps {
		if create_surface(&loop, app) == nil { return false }
	}

	watch := sdl.AddEventWatch(surface_exposed, &loop)
	defer if watch { sdl.RemoveEventWatch(surface_exposed, &loop) }

	event: sdl.Event
	for {
		drain_surface_posts(&loop)
		drain_surface_timer(&loop)
		for i := 0; i < len(loop.windows); {
			surface := loop.windows[i]
			if surface.closing {
				destroy_surface_at(&loop, i)
				continue
			}
			if surface.dirty { present_surface(surface) }
			i += 1
		}
		if len(loop.windows) == 0 { return true }

		// A callback during presentation can dirty or close another window.
		// Run another pass before blocking if there is work left to do.
		timeout := surface_timer_timeout(&loop)
		for surface in loop.windows {
			if surface.dirty || surface.closing {
				timeout = 0
				break
			}
		}
		loop.busy = false
		if timeout < 0 {
			if !sdl.WaitEvent(&event) { return sdl_error("Wait for event") }
		} else if !sdl.WaitEventTimeout(&event, timeout) {
			loop.busy = true
			continue
		}
		loop.busy = true
		if event.type == .QUIT { return true }
		if !dispatch_surface_event(&loop, &event) { return false }
	}
}

// Open another window in the same event loop. Call from a UI callback.
// The returned pointer is valid through the new window's stopping callback.
open_surface :: proc(host: ^Surface, app: Surface_App) -> ^Surface {
	if host == nil || host.closing || host.loop.stopping { return nil }
	return create_surface(host.loop, app)
}

// Request closure after the current callback returns.
close_surface :: proc(host: ^Surface) {
	if host != nil { host.closing = true }
}

// Coalesce redraws until the next event-loop pass. Call on the UI thread.
// For a worker, post a callback via a Surface_Mailbox.
request_redraw :: proc(host: ^Surface) {
	if host != nil && !host.closing { host.dirty = true }
}

@(private)
create_surface :: proc(loop: ^Surface_Loop, app: Surface_App) -> ^Surface {
	if app.frame == nil { return nil }
	w := app.width if app.width > 0 else 1230
	h := app.height if app.height > 0 else 800
	window := sdl.CreateWindow(app.title, w, h, sdl.WINDOW_RESIZABLE | sdl.WINDOW_HIGH_PIXEL_DENSITY)
	if window == nil {
		sdl_error("Create window")
		return nil
	}

	surface := new(Surface)
	surface^ = {app = app, window = window, id = core.Window_ID(sdl.GetWindowID(window)),
		loop = loop, dirty = true}
	canvas_ok: bool
	if app.gpu {
		canvas_ok = init_surface_gpu(surface)
	} else {
		surface.renderer = sdl.CreateRenderer(window, nil)
		if surface.renderer != nil {
			canvas_ok = init_canvas(&surface.canvas, surface.renderer, app.secondary_font)
		}
	}
	if !canvas_ok {
		sdl_error("Initialize canvas")
		if surface.renderer != nil || app.gpu { destroy_canvas(&surface.canvas) }
		if surface.renderer != nil { sdl.DestroyRenderer(surface.renderer) }
		sdl.DestroyWindow(window)
		free(surface)
		return nil
	}
	set_surface_minimum(surface)
	append(&loop.windows, surface)
	register_surface_mailbox(loop.queue, surface.id)
	if app.ready != nil { app.ready(app.user, surface) }
	return surface
}

@(private)
destroy_surface_at :: proc(loop: ^Surface_Loop, index: int) {
	surface := loop.windows[index]
	ordered_remove(&loop.windows, index)
	surface.closing = true
	unregister_surface_mailbox(loop.queue, surface.id)
	discard_surface_timers(loop, surface.id)
	if surface.app.stopping != nil { surface.app.stopping(surface.app.user, surface) }
	destroy_light(surface)
	destroy_canvas(&surface.canvas)
	if surface.renderer != nil { sdl.DestroyRenderer(surface.renderer) }
	sdl.DestroyWindow(surface.window)
	free(surface)
}

@(private)
find_surface :: proc(loop: ^Surface_Loop, id: core.Window_ID) -> ^Surface {
	for surface in loop.windows {
		if surface.id == id && !surface.closing { return surface }
	}
	return nil
}

// Returns the ratio of framebuffer pixels to one logical drawing unit.
surface_scale :: proc(host: ^Surface) -> f32 {
	scale := sdl.GetWindowDisplayScale(host.window)
	return scale if scale > 0 else 1
}

@(private)
surface_window_to_logical :: proc(host: ^Surface) -> f32 {
	density := sdl.GetWindowPixelDensity(host.window)
	return (density if density > 0 else 1) / surface_scale(host)
}

@(private)
set_surface_minimum :: proc(surface: ^Surface) {
	ratio := 1 / surface_window_to_logical(surface)
	size := surface.app.minimum
	w := size.w if size.w > 0 else MIN_WIDTH
	h := size.h if size.h > 0 else MIN_HEIGHT
	sdl.SetWindowMinimumSize(surface.window, c.int(math.ceil(w * ratio)), c.int(math.ceil(h * ratio)))
}

@(private)
surface_exposed :: proc "c" (user: rawptr, event: ^sdl.Event) -> bool {
	if event.type == .WINDOW_EXPOSED && sdl.IsMainThread() {
		context = runtime.default_context()
		loop := cast(^Surface_Loop)user
		// SDL can wait inside a native resize modal loop on some platforms.
		// Paint the exposed window there as SDL recommends.
		if !loop.busy {
			if surface := find_surface(loop, core.Window_ID(event.window.windowID)); surface != nil {
				loop.busy = true
				if !snapshot_current(surface) { present_surface(surface) }
				loop.busy = false
			}
		}
	}
	return true
}

@(private)
present_surface :: proc(surface: ^Surface) {
	if surface.painting || surface.closing { return }
	surface.dirty = false
	if .MINIMIZED in sdl.GetWindowFlags(surface.window) { return }
	surface.painting = true
	defer surface.painting = false

	scale := surface_scale(surface)
	if surface.app.gpu {
		if present_light(surface, scale) { return }
		if viewport, draw := begin_gpu_frame(&surface.canvas, scale).?; draw {
			surface.app.frame(surface.app.user, &surface.canvas, viewport)
			end_gpu_frame(&surface.canvas)
		}
		return
	}

	w, h: c.int
	if !sdl.GetRenderOutputSize(surface.renderer, &w, &h) || w <= 0 || h <= 0 { return }
	sdl.SetRenderScale(surface.renderer, scale, scale)
	clear_clip(&surface.canvas)
	surface.app.frame(surface.app.user, &surface.canvas, {0, 0, f32(w) / scale, f32(h) / scale})
	sdl.RenderPresent(surface.renderer)
}

// Reserve only the non-interactive part of a custom titlebar, in logical units.
// Update on resize. An empty region restores normal hit testing.
set_drag_region :: proc(host: ^Surface, region: Rect) -> bool {
	if host == nil || host.window == nil { return false }
	if region.w <= 0 || region.h <= 0 { return sdl.SetWindowHitTest(host.window,nil,nil) }
	host.drag_region = region
	return sdl.SetWindowHitTest(host.window,proc "c" (_:^sdl.Window, point:^sdl.Point, data:rawptr) -> sdl.HitTestResult {
		context = runtime.default_context()
		current := cast(^Surface)data
		scale := surface_window_to_logical(current)
		if core.contains(current.drag_region,f32(point.x)*scale,f32(point.y)*scale) { return .DRAGGABLE }
		return .NORMAL
	},host)
}
