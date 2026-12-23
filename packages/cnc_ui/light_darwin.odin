package cnc_ui

import "core:c"
import CG "core:sys/darwin/CoreGraphics"
import NS "vendor:darwin/AppKit"
import CA "vendor:darwin/QuartzCore"
import sdl "vendor:sdl3"

Snapshot_Layer :: CA.Layer

@(private)
init_light :: proc(host: ^Surface) -> bool {
	window := cast(^NS.Window)sdl.GetPointerProperty(sdl.GetWindowProperties(host.window),sdl.PROP_WINDOW_COCOA_WINDOW_POINTER,nil)
	if window == nil { return false }
	view := window->contentView()
	view->setWantsLayer(true)
	parent := view->layer()
	if parent == nil { return false }
	if !init_canvas_fonts(&host.canvas,host.app.secondary_font) {
		destroy_canvas(&host.canvas)
		return false
	}
	layer := CA.Layer.alloc()->init()
	if layer == nil { destroy_canvas(&host.canvas); return false }
	parent->addSublayer(layer)
	host.light.layer = layer
	return true
}

@(private)
destroy_light :: proc(host: ^Surface) {
	if layer := host.light.layer; layer != nil {
		layer->removeFromSuperlayer()
		layer->release()
		host.light = {}
	}
}

@(private)
raster_snapshot :: proc(host: ^Surface, scale: f32) -> bool {
	w,h: c.int
	if !sdl.GetWindowSizeInPixels(host.window,&w,&h) || w<=0 || h<=0 { return false }
	pixels := sdl.CreateSurface(w,h,.RGBA8888)
	if pixels == nil { return false }
	// The data provider owns the pixels. Release the SDL renderer before
	// Core Animation can read them on a different thread.
	provider := CG.DataProviderCreateWithData(pixels,pixels.pixels,c.size_t(pixels.pitch)*c.size_t(h),
		proc "c" (info,data: rawptr, size: c.size_t) { sdl.DestroySurface(cast(^sdl.Surface)info) })
	if provider == nil { sdl.DestroySurface(pixels); return false }
	defer CG.DataProviderRelease(provider)
	if !paint_snapshot(host,pixels,scale) { return false }
	space := CG.ColorSpaceCreateDeviceRGB()
	if space == nil { return false }
	defer CG.ColorSpaceRelease(space)
	// SDL RGBA8888 is packed into a little-endian word on Apple Silicon.
	flags := CG.BitmapInfo(CG.BitmapByteOrder32Host | int(CG.ImageAlphaInfo.NoneSkipLast))
	image := CG.ImageCreate(c.size_t(w),c.size_t(h),8,32,c.size_t(pixels.pitch),space,flags,provider,nil,false,.Default)
	if image == nil { return false }
	defer CG.ImageRelease(image)
	CA.Transaction.begin()
	defer CA.Transaction.commit()
	CA.Transaction.setDisableActions(true)
	layer := host.light.layer
	layer->setFrame(layer->superlayer()->bounds())
	layer->setContentsScale(f64(scale))
	layer->setContents(cast(CA.id)image)
	host.light.width, host.light.height = w,h
	return true
}
