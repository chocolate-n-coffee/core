package cnc_ui

import "core:c"
import "core:math"
import "core:strings"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

Color :: struct {
	r, g, b, a: u8,
}

rgb :: proc(r, g, b: u8) -> Color {
	return {r, g, b, 255}
}

Typeface :: core.Typeface

Canvas :: struct {
	renderer: ^sdl.Renderer,
	gpu: GPU_Canvas,
	text_engine: ^ttf.TextEngine,
	font_data: [Typeface][]byte,
	fonts: map[Canvas_Font_Key]^ttf.Font,
	ttf_initialized: bool,
	text_cache: Text_Cache,
}

init_canvas :: proc(canvas: ^Canvas, renderer: ^sdl.Renderer, secondary_font: []byte) -> (ok: bool) {
	defer if !ok { cleanup_canvas_failure(canvas) }
	canvas.renderer = renderer
	if !init_canvas_fonts(canvas, secondary_font) { return false }
	canvas.text_engine = ttf.CreateRendererTextEngine(renderer)
	return canvas.text_engine != nil && sdl.SetRenderDrawBlendMode(renderer, sdl.BLENDMODE_BLEND)
}

@(private)
cleanup_canvas_failure :: proc(canvas: ^Canvas) {
	error := strings.clone(string(sdl.GetError()))
	defer delete(error)
	destroy_canvas(canvas)
	if len(error) > 0 { sdl.SetError("%.*s", c.int(len(error)), raw_data(error)) }
}

destroy_canvas :: proc(canvas: ^Canvas) {
	gpu := &canvas.gpu
	if gpu.command != nil { end_gpu_frame(canvas) }
	destroy_text_cache(canvas)
	if gpu.device != nil {
		clear_gpu_text(gpu)
		for engine in gpu.text_engines {
			if engine != nil { ttf.DestroyGPUTextEngine(engine) }
		}
		destroy_gpu_canvas(gpu)
	} else if canvas.text_engine != nil {
		ttf.DestroyRendererTextEngine(canvas.text_engine)
	}
	for key, font in canvas.fonts { if key.face == .Secondary { ttf.ClearFallbackFonts(font) } }
	for _, font in canvas.fonts { ttf.CloseFont(font) }
	delete(canvas.fonts)
	delete(canvas.font_data[.Secondary])
	if canvas.ttf_initialized { ttf.Quit() }
	canvas^ = {}
}

fill :: proc(canvas: ^Canvas, rect: Rect, color: Color) {
	if rect.w <= 0 || rect.h <= 0 || color.a == 0 { return }
	if canvas.gpu.device != nil {
		gpu_fill(&canvas.gpu, rect, color)
	} else {
		s := canvas_text_scale(canvas)
		target := sdl.FRect{rect.x*s, rect.y*s, rect.w*s, rect.h*s}
		sdl.SetRenderDrawColor(canvas.renderer, color.r, color.g, color.b, color.a)
		sdl.RenderFillRect(canvas.renderer, &target)
	}
}

stroke_rect :: proc(canvas: ^Canvas, rect: Rect, width: f32, color: Color) {
	w := min(width, rect.w / 2, rect.h / 2)
	if w <= 0 { return }
	fill(canvas, {rect.x, rect.y, rect.w, w}, color)
	fill(canvas, {rect.x, rect.y + rect.h - w, rect.w, w}, color)
	fill(canvas, {rect.x, rect.y + w, w, rect.h - 2 * w}, color)
	fill(canvas, {rect.x + rect.w - w, rect.y + w, w, rect.h - 2 * w}, color)
}

fill_rounded :: proc(canvas: ^Canvas, rect: Rect, radius: f32, color: Color) {
	if rect.w <= 0 || rect.h <= 0 || color.a == 0 { return }
	radius := clamp(radius, 0, min(rect.w, rect.h) * 0.5)
	if radius < 1 {
		fill(canvas, rect, color)
		return
	}
	fill(canvas, {rect.x, rect.y + radius, rect.w, rect.h - 2 * radius}, color)
	strips := int(clamp(math.ceil(radius * canvas_text_scale(canvas)), 1, 24))
	step := radius / f32(strips)
	for i in 0..<strips {
		y := f32(i) * step
		dy := radius - y - step / 2
		x := radius - math.sqrt(radius * radius - dy * dy)
		fill(canvas, {rect.x + x, rect.y + y, rect.w - 2 * x, step}, color)
		fill(canvas, {rect.x + x, rect.y + rect.h - y - step, rect.w - 2 * x, step}, color)
	}
}

set_clip :: proc(canvas: ^Canvas, rect: Rect) {
	if canvas.gpu.device != nil {
		set_gpu_clip(&canvas.gpu, rect)
	} else {
		s := canvas_text_scale(canvas)
		x, y := math.floor(rect.x*s), math.floor(rect.y*s)
		w := math.ceil((rect.x + rect.w)*s) - x if rect.w > 0 else 0
		h := math.ceil((rect.y + rect.h)*s) - y if rect.h > 0 else 0
		clip := sdl.Rect{c.int(x), c.int(y), c.int(w), c.int(h)}
		sdl.SetRenderClipRect(canvas.renderer, &clip)
	}
}

clear_clip :: proc(canvas: ^Canvas) {
	if canvas.gpu.device != nil {
		canvas.gpu.clip = canvas.gpu.extent
	} else {
		sdl.SetRenderClipRect(canvas.renderer, nil)
	}
}
