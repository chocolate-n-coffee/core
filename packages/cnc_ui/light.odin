package cnc_ui

import "core:c"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

// Only platforms with a snapshot presenter can defer GPU initialization.
@(private)
init_surface_gpu :: proc(host: ^Surface) -> bool {
	app := &host.app
	when ODIN_OS == .Darwin {
		if app.adaptive && !app.animated && light_fits(host.window) && init_light(host) {
			return true
		}
	}
	return init_gpu_canvas(&host.canvas, host.window, app.secondary_font, 2 if app.animated else 1)
}

when ODIN_OS != .Darwin {
	Snapshot_Layer :: struct {}
	@(private)
	destroy_light :: proc(_: ^Surface) {}
	@(private)
	raster_snapshot :: proc(_: ^Surface, _: f32) -> bool { return false }
}

// Limit raster cost by logical area and cap the pixel buffer at 6 MiB.
Light_Surface :: struct {
	layer: ^Snapshot_Layer,
	width, height: c.int,
	burst_start: u64,
	draws: int,
}

@(private)
light_fits :: proc(window: ^sdl.Window) -> bool {
	w,h,pw,ph: c.int
	return sdl.GetWindowSize(window,&w,&h) && sdl.GetWindowSizeInPixels(window,&pw,&ph) &&
	       light_size(w,h,pw,ph)
}

// The presenter retains the image through exposure. A duplicate show or expose
// notification must not count as a new frame in the promotion heuristic.
@(private)
snapshot_current :: proc(host: ^Surface) -> bool {
	if host.light.layer == nil || host.dirty || host.light.width == 0 { return false }
	w,h: c.int
	return sdl.GetWindowSizeInPixels(host.window,&w,&h) && w == host.light.width &&
	       h == host.light.height && surface_scale(host) == host.canvas.gpu.scale
}

@(private)
light_size :: proc(w,h,pw,ph: c.int) -> bool {
	return w>0 && h>0 && pw>0 && ph>0 && i64(w)*i64(h)<=768*768 && i64(pw)*i64(ph)<=1536*1024
}

@(private)
light_busy :: proc(light: ^Light_Surface, now: u64) -> bool {
	if light.draws == 0 || now-light.burst_start > 160 {
		light.burst_start,light.draws = now,0
	}
	light.draws += 1
	return light.draws >= 5
}

@(private)
present_light :: proc(host: ^Surface, scale: f32) -> bool {
	if host.light.layer == nil { return false }
	// Promotion is one way. Keep the last image and fonts alive if GPU
	// initialization fails, including when resizing between displays.
	if light_fits(host.window) && !light_busy(&host.light,sdl.GetTicks()) {
		if raster_snapshot(host,scale) { return true }
	}
	next: Canvas
	if init_gpu_canvas(&next,host.window,host.app.secondary_font) {
		destroy_light(host)
		destroy_canvas(&host.canvas)
		host.canvas = next
		return false
	}
	if !raster_snapshot(host,scale) { sdl.Log("CNC snapshot failed: %s",sdl.GetError()) }
	return true
}

@(private)
paint_snapshot :: proc(host: ^Surface, pixels: ^sdl.Surface, scale: f32) -> bool {
	canvas := &host.canvas
	canvas.renderer = sdl.CreateSoftwareRenderer(pixels)
	if canvas.renderer == nil { return false }
	defer {
		sdl.DestroyRenderer(canvas.renderer)
		canvas.renderer = nil
	}
	if !sdl.SetRenderDrawBlendMode(canvas.renderer,sdl.BLENDMODE_BLEND) { return false }
	props := sdl.CreateProperties()
	if props == 0 { return false }
	defer sdl.DestroyProperties(props)
	if !sdl.SetPointerProperty(props,ttf.PROP_RENDERER_TEXT_ENGINE_RENDERER,canvas.renderer) ||
	   !sdl.SetNumberProperty(props,ttf.PROP_RENDERER_TEXT_ENGINE_ATLAS_TEXTURE_SIZE,256) { return false }
	canvas.text_engine = ttf.CreateRendererTextEngineWithProperties(props)
	if canvas.text_engine == nil { return false }
	defer {
		for &slot in canvas.text_cache.slots {
			if slot.label != nil { ttf.DestroyText(slot.label); slot.label = nil }
		}
		ttf.DestroyRendererTextEngine(canvas.text_engine)
		canvas.text_engine = nil
	}
	canvas.gpu.scale = scale
	host.app.frame(host.app.user,canvas,{0,0,f32(pixels.w)/scale,f32(pixels.h)/scale})
	return sdl.RenderPresent(canvas.renderer)
}
