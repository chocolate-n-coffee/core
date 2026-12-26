package cnc_ui

import NS "vendor:darwin/AppKit"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

mac_window :: proc(host: ^Surface) -> ^NS.Window {
	return cast(^NS.Window)sdl.GetPointerProperty(sdl.GetWindowProperties(host.window), sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil)
}

// SDL owns its window chrome. Keep the same in-content header as other fallback hosts.
enable_unified_titlebar :: proc(_: ^Surface) {}
titlebar_metrics :: proc(_: ^Surface) -> core.Size { return {} }
titlebar_input :: proc(_: ^Surface, _: f32, _: []core.Control) {}
