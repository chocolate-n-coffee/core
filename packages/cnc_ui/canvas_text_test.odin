package cnc_ui

import "core:testing"
import "core:unicode/utf8"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

@(test)
sdl_ttf_measurement_and_wrapping :: proc(t: ^testing.T) {
	canvas: Canvas
	defer destroy_canvas(&canvas)
	if !testing.expectf(t, init_canvas_fonts(&canvas, nil), "Initialize fonts: %s", sdl.GetError()) {
		return
	}

	size: f32 = 20
	font := font_for(&canvas, .UI, size)
	for ch in "éüñ" { testing.expectf(t, ttf.FontHasGlyph(font, u32(ch)), "Missing fixture glyph %c", ch) }

	label := "Café über mañana"
	width := text_width(&canvas, label, size)
	testing.expect(t, width > 0 && text_width(&canvas, label, size * 2) > width)
	testing.expect(t, width != text_width(&canvas, "Caf? ?ber ma?ana", size))
	testing.expect(t, text_width(&canvas, label, size, .Secondary) == width)
	testing.expect(t, text_width(&canvas, "", size) == 0)
	testing.expect(t, line_height(&canvas, size) > 0)

	wide := measure_wrapped(&canvas, label, size, width + 5)
	narrow := measure_wrapped(&canvas, label, size, width / 2)
	newline := measure_wrapped(&canvas, "Café\nüber mañana", size, width + 5)
	testing.expect(t, wide.w == width && wide.h >= line_height(&canvas, size))
	testing.expect(t, narrow.w <= width / 2 && narrow.h > wide.h)
	testing.expect(t, newline.h > wide.h)
	testing.expect(t, measure_wrapped(&canvas, "ééé", size, 1).h > wide.h)
	testing.expect(t, measure_wrapped(&canvas, "", size, width) == {})
	testing.expect(t, measure_wrapped(&canvas, label, size, 0) == {})

	line_advance: f32 = 29
	testing.expect(t, paragraph(&canvas, "Café\nüber mañana", {0, 0, width + 5, 0}, size,
		line_advance, {}, false) == 2 * line_advance)

	truncated_width := text_width(&canvas, "Café...", size)
	fitted, storage := fit_text(font, label, i32(truncated_width))
	defer delete(storage)
	testing.expect(t, fitted == "Café..." && utf8.valid_string(fitted))
	testing.expect(t, text_width(&canvas, fitted, size) <= truncated_width)

	destroy_canvas(&canvas)
	newsreader :: #load("../../apps/margin/assets/Newsreader.ttf")
	if !testing.expectf(t, init_canvas_fonts(&canvas, newsreader), "Initialize Newsreader: %s", sdl.GetError()) {
		return
	}
	secondary := font_for(&canvas, .Secondary, size)
	testing.expect(t, ttf.FontHasGlyph(secondary, u32('é')))
	secondary_width := text_width(&canvas, label, size, .Secondary)
	testing.expect(t, secondary_width > 0 && secondary_width != width)
}

@(test)
canvas_reuses_labels_and_owns_cache_keys :: proc(t: ^testing.T) {
	surface := sdl.CreateSurface(256, 96, .RGBA8888)
	if !testing.expect(t, surface != nil) { return }
	defer sdl.DestroySurface(surface)
	renderer := sdl.CreateSoftwareRenderer(surface)
	if !testing.expect(t, renderer != nil) { return }
	defer sdl.DestroyRenderer(renderer)
	canvas: Canvas
	if !testing.expect(t, init_canvas(&canvas, renderer, nil)) { return }
	defer destroy_canvas(&canvas)

	font := font_for(&canvas, .UI, 16)
	source := [?]byte{'W', 'W', 'W'}
	wide := text_width(&canvas, string(source[:]), 16)
	entry := text_entry(&canvas, font, "WWW", 0)
	source[0] = 'i'
	testing.expect_value(t, entry.value, "WWW")
	testing.expect(t, wide > text_width(&canvas, string(source[:]), 16))

	text(&canvas, "Save changes", 0, 0, 16, rgb(255, 0, 0), 60)
	first := text_entry(&canvas, font, "Save changes", -60).label
	testing.expect(t, first != nil)
	sdl.RenderPresent(renderer)
	text(&canvas, "Save changes", 10, 30, 16, rgb(0, 255, 0), 60)
	testing.expect(t, text_entry(&canvas, font, "Save changes", -60).label == first)

	bounds := Rect{0, 0, 80, 96}
	height := paragraph(&canvas, "one two three four", bounds, 16, 24, {}, false)
	testing.expect(t, height > 24)
	for i in 0..<2 {
		testing.expect_value(t, paragraph(&canvas, "one two three four", bounds, 16, 24,
			rgb(255, 255, 255)), height)
		sdl.RenderPresent(renderer)
	}
	// More distinct widths than slots must evict labels without growing storage.
	slots := len(canvas.text_cache.slots)
	for i in 0..<(slots + 1) {
		text(&canvas, "Example", 0, 0, 16, rgb(255, 255, 255), f32(i + 100))
	}
	testing.expect_value(t, len(canvas.text_cache.slots), slots)
	long: [4097]byte
	for &ch in long { ch = 'a' }
	testing.expect(t, text_entry(&canvas, font, string(long[:]), 0) == nil)
	testing.expect(t, text_width(&canvas, string(long[:]), 16) > wide)
}
