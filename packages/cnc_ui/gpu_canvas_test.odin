#+vet !unused-imports
package cnc_ui

import "core:testing"
import sdl "vendor:sdl3"

when #config(CNC_GPU_SMOKE, false) {
	// Run on the main thread with -define:ODIN_TEST_INLINE=true.
	@(test)
	sdl_gpu_canvas_pixels :: proc(t: ^testing.T) {
		if !testing.expectf(t, sdl.Init(sdl.INIT_VIDEO), "Initialize video: %s", sdl.GetError()) { return }
		defer sdl.Quit()
		window := sdl.CreateWindow("CNC GPU smoke test", 192, 96, sdl.WINDOW_HIGH_PIXEL_DENSITY)
		if !testing.expectf(t, window != nil, "Create window: %s", sdl.GetError()) { return }
		defer sdl.DestroyWindow(window)
		canvas: Canvas
		if !testing.expectf(t, init_gpu_canvas(&canvas, window, nil), "Initialize GPU: %s", sdl.GetError()) { return }
		defer destroy_canvas(&canvas)

		viewport, frame := begin_gpu_frame(&canvas, 2).?
		if !testing.expectf(t, frame, "Acquire frame: %s", sdl.GetError()) { return }
		defer end_gpu_frame(&canvas)
		gpu := &canvas.gpu
		w, h := u32(gpu.extent.w), u32(gpu.extent.h)
		testing.expect(t, viewport.w == f32(w) / 2 && viewport.h == f32(h) / 2)

		fill(&canvas, viewport, rgb(0, 0, 0))
		set_clip(&canvas, {12, 8, 9, 10})
		fill(&canvas, {8, 8, 14, 10}, rgb(0, 255, 0))
		fill(&canvas, {14, 8, 4, 10}, {255, 255, 255, 128})
		set_clip(&canvas, {40, 12, 16, 25})
		canvas.text_cache.slots = make([]Text_Entry, 1)
		draw_wrapped(&canvas, "Café", {38, 12, 48, 0}, 22, rgb(255, 255, 255))
		clear_clip(&canvas)

		// Force eviction while the clipped text still references the GPU atlas.
		font := font_for(&canvas, .UI, 22)
		testing.expect(t, canvas.text_cache.slots[0].label != nil)
		_ = text_entry(&canvas, font, "Other", 96)
		testing.expect(t, len(gpu.frame_text) == 1)

		format := sdl.GetGPUSwapchainTextureFormat(gpu.device, window)
		offscreen := sdl.CreateGPUTexture(gpu.device, {
			type = .D2, format = format, usage = {.COLOR_TARGET},
			width = w, height = h, layer_count_or_depth = 1, num_levels = 1,
		})
		if !testing.expectf(t, offscreen != nil, "Create verification target: %s", sdl.GetError()) { return }
		defer sdl.ReleaseGPUTexture(gpu.device, offscreen)
		readback := sdl.CreateGPUTransferBuffer(gpu.device, {usage = .DOWNLOAD, size = w * h * 4})
		if !testing.expectf(t, readback != nil, "Create readback buffer: %s", sdl.GetError()) { return }
		defer sdl.ReleaseGPUTransferBuffer(gpu.device, readback)

		swapchain := gpu.target
		gpu.target = offscreen
		encoded := encode_gpu_frame(gpu)
		gpu.target = swapchain
		if !testing.expectf(t, encoded, "Encode GPU frame: %s", sdl.GetError()) { return }
		pass := sdl.BeginGPUCopyPass(gpu.command)
		sdl.DownloadFromGPUTexture(pass, {texture = offscreen, w = w, h = h, d = 1},
			{transfer_buffer = readback})
		sdl.EndGPUCopyPass(pass)
		end_gpu_frame(&canvas)
		testing.expect_value(t, len(gpu.frame_text), 0)
		if !testing.expectf(t, sdl.WaitForGPUIdle(gpu.device), "Wait for readback: %s", sdl.GetError()) { return }

		pixels := cast([^][4]u8)sdl.MapGPUTransferBuffer(gpu.device, readback, false)
		if !testing.expectf(t, pixels != nil, "Map readback: %s", sdl.GetError()) { return }
		defer sdl.UnmapGPUTransferBuffer(gpu.device, readback)
		testing.expect(t, pixels[17 * w + 25] == {0, 255, 0, 255})
		blended := pixels[17 * w + 30]
		testing.expect(t, blended[0] > 0 && blended[0] < 255 &&
			blended[1] == 255 && blended[2] == blended[0] && blended[3] == 255)
		testing.expect(t, pixels[17 * w + 20] == {0, 0, 0, 255})
		testing.expect(t, pixels[36 * w + 25] == {0, 0, 0, 255})

		text_pixels, escaped_pixels: int
		for y in 24..<74 {
			for x in 75..<172 {
				pixel := pixels[int(w) * y + x]
				if pixel[0] == 0 { continue }
				if x >= 80 && x < 112 {
					text_pixels += 1
				} else {
					escaped_pixels += 1
				}
			}
		}
		testing.expectf(t, text_pixels > 30 && escaped_pixels == 0,
			"Expected clipped text, got %d text pixels and %d outside the clip", text_pixels, escaped_pixels)
	}
}
