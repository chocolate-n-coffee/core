package cnc_ui

import NS "vendor:darwin/AppKit"
import sdl "vendor:sdl3"

mac_window :: proc(host: ^Surface) -> ^NS.Window {
	return cast(^NS.Window)sdl.GetPointerProperty(sdl.GetWindowProperties(host.window), sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil)
}
