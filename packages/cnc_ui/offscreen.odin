package cnc_ui

import sdl "vendor:sdl3"

// Owns the software canvas and its backing store. Keep the target at a
// stable address while an application session is bound to its canvas.
Offscreen :: struct {
	canvas: Canvas,
	image: ^sdl.Surface,
}

init_offscreen :: proc(target: ^Offscreen, width, height: i32, secondary_font: []byte) -> bool {
	image := sdl.CreateSurface(width, height, .RGBA8888)
	if image == nil { return false }
	renderer := sdl.CreateSoftwareRenderer(image)
	if renderer == nil || !init_canvas(&target.canvas, renderer, secondary_font) {
		if renderer != nil { sdl.DestroyRenderer(renderer) }
		sdl.DestroySurface(image)
		return false
	}
	target.image = image
	return true
}

destroy_offscreen :: proc(target: ^Offscreen) {
	if target.image == nil { return }
	renderer := target.canvas.renderer
	destroy_canvas(&target.canvas)
	sdl.DestroyRenderer(renderer)
	sdl.DestroySurface(target.image)
	target^ = {}
}

present_offscreen :: proc(target: ^Offscreen) -> bool {
	return sdl.RenderPresent(target.canvas.renderer)
}

save_offscreen :: proc(target: ^Offscreen, path: cstring) -> bool {
	return sdl.SavePNG(target.image, path)
}
