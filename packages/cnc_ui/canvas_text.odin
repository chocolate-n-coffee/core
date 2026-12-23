package cnc_ui

import "base:runtime"
import "core:c"
import "core:mem"
import "core:math"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

FONT :: #load("assets/AtkinsonHyperlegible-Regular.ttf")

Canvas_Font_Key :: struct {
	face: Typeface,
	pixels: f32,
	line_skip: c.int,
}

@(private)
init_canvas_fonts :: proc(canvas: ^Canvas, secondary_font: []byte) -> bool {
	if !ttf.Init() { return false }
	canvas.ttf_initialized = true
	canvas.text_cache.allocator = context.allocator
	canvas.font_data[.UI] = FONT
	canvas.font_data[.Secondary] = slice.clone(secondary_font)
	return font_for(canvas, .UI, 16) != nil && font_for(canvas, .Secondary, 16) != nil
}

@(private)
canvas_text_scale :: proc(canvas: ^Canvas) -> f32 {
	return canvas.gpu.scale if canvas.gpu.scale > 0 else 1
}

@(private)
font_for :: proc(canvas: ^Canvas, face: Typeface, size: f32, line_skip: c.int = 0) -> ^ttf.Font {
	if !(size > 0) { return nil }
	key := Canvas_Font_Key{
		face = face if len(canvas.font_data[face]) > 0 else .UI,
		pixels = size * canvas_text_scale(canvas),
		line_skip = line_skip,
	}
	if font, found := canvas.fonts[key]; found { return font }
	data := canvas.font_data[key.face]
	if len(data) == 0 { return nil }
	stream := sdl.IOFromConstMem(raw_data(data), len(data))
	if stream == nil { return nil }
	font := ttf.OpenFontIO(stream, true, key.pixels)
	if font == nil { return nil }
	if line_skip > 0 { ttf.SetFontLineSkip(font, line_skip) }
	if key.face == .Secondary {
		if fallback := font_for(canvas, .UI, size, line_skip); fallback != nil {
			_ = ttf.AddFallbackFont(font, fallback)
		}
	}
	canvas.fonts[key] = font
	return font
}

line_height :: proc(canvas: ^Canvas, size: f32, face := Typeface.UI) -> f32 {
	font := font_for(canvas, face, size)
	if font == nil { return 0 }
	return f32(ttf.GetFontHeight(font)) / canvas_text_scale(canvas)
}

@(private)
single_line :: proc(value: string) -> string {
	if index := strings.index_any(value, "\r\n"); index >= 0 { return value[:index] }
	return value
}

@(private)
font_text_width :: proc(font: ^ttf.Font, value: string) -> c.int {
	width: c.int
	if len(value) > 0 {
		ttf.GetStringSize(font, raw_data(value), len(value), &width, nil)
	}
	return width
}

@(private)
Text_Cache :: struct {
	allocator: mem.Allocator,
	slots: []Text_Entry,
	sequence: u64,
}

@(private)
Text_Entry :: struct {
	font: ^ttf.Font,
	value: string,
	// Zero for intrinsic width, negative for ellipsis, positive for wrapping.
	width: c.int,
	label: ^ttf.Text,
	w, h, lines: c.int,
	measured: bool,
	used: u64,
}

@(private)
release_label :: proc(canvas: ^Canvas, label: ^ttf.Text) {
	if label == nil { return }
	canvas.gpu.generation += 1 // Cached vertices may refer to these atlas slots.
	// Eviction can happen after vertices reference this label's atlas slots.
	if canvas.gpu.command != nil {
		append(&canvas.gpu.frame_text, label)
	} else {
		ttf.DestroyText(label)
	}
}

@(private)
destroy_text_cache :: proc(canvas: ^Canvas) {
	cache := &canvas.text_cache
	for entry in cache.slots {
		release_label(canvas, entry.label)
		delete(entry.value, cache.allocator)
	}
	if cache.slots != nil { delete(cache.slots, cache.allocator) }
}

@(private)
text_entry :: proc(canvas: ^Canvas, font: ^ttf.Font, value: string, width: c.int) -> ^Text_Entry {
	cache := &canvas.text_cache
	if len(value) > 4096 || cache.allocator.procedure == nil { return nil }
	if cache.slots == nil {
		cache.slots = make([]Text_Entry, 512, cache.allocator)
		if cache.slots == nil { return nil }
	}
	seed := (uintptr(font) >> 4) ~ uintptr(u32(width))
	hash := runtime.default_hasher_fixed(raw_data(value), seed, len(value))
	// Probe a bounded set so colliding hot labels don't evict each other every frame.
	cache.sequence += 1
	base := int(hash % uintptr(len(cache.slots)))
	entry := &cache.slots[base]
	for i in 0..<min(4,len(cache.slots)) {
		candidate := &cache.slots[(base+i)%len(cache.slots)]
		if candidate.font == font && candidate.width == width && candidate.value == value {
			candidate.used = cache.sequence
			return candidate
		}
		if candidate.used < entry.used { entry = candidate }
	}
	// Callers may pass frame-local strings or mutable editor buffers.
	owned, err := strings.clone(value, cache.allocator)
	if err != nil { return nil }
	release_label(canvas, entry.label)
	delete(entry.value, cache.allocator)
	entry^ = {font = font, value = owned, width = width, used = cache.sequence}
	return entry
}

text_width :: proc(canvas: ^Canvas, value: string, size: f32, face := Typeface.UI) -> f32 {
	font := font_for(canvas, face, size)
	line := single_line(value)
	if font == nil || len(line) == 0 { return 0 }
	entry := text_entry(canvas, font, line, 0)
	if entry == nil { return f32(font_text_width(font, line)) / canvas_text_scale(canvas) }
	if !entry.measured {
		entry.measured = ttf.GetStringSize(font, raw_data(line), len(line), &entry.w, nil)
	}
	return f32(entry.w) / canvas_text_scale(canvas)
}

@(private)
fit_text :: proc(font: ^ttf.Font, value: string, width: c.int) -> (fitted: string, storage: []byte) {
	if font_text_width(font, value) <= width { return value, nil }

	ellipsis :: "..."
	remaining := width - font_text_width(font, ellipsis)
	if remaining < 0 { return "", nil }
	if remaining == 0 { return ellipsis, nil }

	prefix: c.size_t
	if !ttf.MeasureString(font, raw_data(value), len(value), remaining, nil, &prefix) {
		return "", nil
	}
	storage = make([]byte, int(prefix) + len(ellipsis))
	copy(storage, value[:prefix])
	for {
		copy(storage[prefix:], ellipsis)
		fitted = string(storage[:int(prefix) + len(ellipsis)])
		if font_text_width(font, fitted) <= width { return fitted, storage }
		_, bytes := utf8.decode_last_rune_in_string(value[:prefix])
		prefix -= c.size_t(bytes)
	}
}

// SDL_ttf adds pages as the glyph set grows. Keep large faces in a separate
// engine so that one heading never invalidates cached body-text vertices.
@(private)
paint_engine :: proc(canvas: ^Canvas, font: ^ttf.Font) -> ^ttf.TextEngine {
	if canvas.gpu.device == nil { return canvas.text_engine }
	side, slot := 256, 0
	for side < 4*int(ttf.GetFontHeight(font)) && slot < len(canvas.gpu.text_engines)-1 {
		side *= 2
		slot += 1
	}
	engine := &canvas.gpu.text_engines[slot]
	if engine^ == nil {
		props := sdl.CreateProperties()
		if props == 0 { return nil }
		defer sdl.DestroyProperties(props)
		if !sdl.SetPointerProperty(props,ttf.PROP_GPU_TEXT_ENGINE_DEVICE,canvas.gpu.device) ||
		   !sdl.SetNumberProperty(props,ttf.PROP_GPU_TEXT_ENGINE_ATLAS_TEXTURE_SIZE,i64(side)) { return nil }
		engine^ = ttf.CreateGPUTextEngineWithProperties(props)
	}
	return engine^
}

text :: proc(canvas: ^Canvas, value: string, x, y, size: f32, color: Color,
	width := f32(1e9), face := Typeface.UI) {
	if !(width > 0) || color.a == 0 { return }
	font := font_for(canvas, face, size)
	if font == nil { return }
	line := single_line(value)
	if len(line) == 0 { return }
	pixels := text_pixel_width(canvas, width)
	entry := text_entry(canvas, font, line, -pixels)
	if entry != nil && entry.label != nil {
		draw_canvas_text(canvas, entry.label, x, y, color)
		return
	}
	fitted, storage := fit_text(font, line, pixels)
	defer delete(storage)
	if len(fitted) == 0 { return }
	engine := paint_engine(canvas,font)
	if engine == nil { return }
	label := ttf.CreateText(engine, font, raw_data(fitted), len(fitted))
	if label == nil { return }
	if entry != nil { entry.label = label }
	draw_canvas_text(canvas, label, x, y, color)
	if entry == nil { release_label(canvas, label) }
}

@(private)
text_pixel_width :: proc(canvas: ^Canvas, width: f32) -> c.int {
	// A zero wrapping width has special meaning to SDL_ttf.
	return c.int(clamp(math.floor(width * canvas_text_scale(canvas)), 1, 1e9))
}

@(private)
wrapped_text :: proc(canvas: ^Canvas, font: ^ttf.Font, value: string, bounds: Rect,
	color: Color, paint: bool) -> (size: core.Size, lines: c.int) {
	if font == nil || len(value) == 0 || !(bounds.w > 0) { return }
	pixels := text_pixel_width(canvas, bounds.w)
	scratch: Text_Entry
	entry := text_entry(canvas, font, value, pixels)
	if entry == nil { entry = &scratch }
	defer release_label(canvas, scratch.label)

	if !entry.measured || (paint && entry.label == nil) {
		engine := paint_engine(canvas,font) if paint else nil
		if paint && engine == nil { return }
		label := ttf.CreateText(engine, font, raw_data(value), len(value))
		if label == nil { return }
		w, h: c.int
		if !ttf.SetTextWrapWidth(label, pixels) || !ttf.GetTextSize(label, &w, &h) {
			ttf.DestroyText(label)
			return
		}
		entry.w, entry.h, entry.lines = w, h, label.num_lines
		entry.measured = true
		if paint { entry.label = label } else { ttf.DestroyText(label) }
	}
	if paint { draw_canvas_text(canvas, entry.label, bounds.x, bounds.y, color) }
	scale := canvas_text_scale(canvas)
	return {f32(entry.w) / scale, f32(entry.h) / scale}, entry.lines
}

measure_wrapped :: proc(canvas: ^Canvas, value: string, size, width: f32, face := Typeface.UI) -> core.Size {
	measured, _ := wrapped_text(canvas, font_for(canvas, face, size), value, {w = width}, {}, false)
	return measured
}

draw_wrapped :: proc(canvas: ^Canvas, value: string, bounds: Rect, size: f32, color: Color,
	face := Typeface.UI) {
	if color.a == 0 { return }
	wrapped_text(canvas, font_for(canvas, face, size), value, bounds, color, true)
}

// Preserve the requested line advance and return the same extent when measuring and painting.
paragraph :: proc(canvas: ^Canvas, value: string, bounds: Rect, size, line_height: f32, color: Color,
	paint := true, face := Typeface.UI) -> f32 {
	if !(line_height > 0) { return 0 }
	scale := canvas_text_scale(canvas)
	line_skip := c.int(clamp(math.round(line_height * scale), 1, 1e9))
	drawing := paint && color.a != 0
	_, lines := wrapped_text(canvas, font_for(canvas, face, size, line_skip), value, bounds, color, drawing)
	return f32(lines) * f32(line_skip) / scale
}

@(private)
draw_canvas_text :: proc(canvas: ^Canvas, label: ^ttf.Text, x, y: f32, color: Color) {
	if canvas.gpu.device != nil {
		gpu_text(&canvas.gpu, label, x, y, color)
	} else if ttf.SetTextColor(label, color.r, color.g, color.b, color.a) {
		scale := canvas_text_scale(canvas)
		ttf.DrawRendererText(label, x*scale, y*scale)
	}
}
