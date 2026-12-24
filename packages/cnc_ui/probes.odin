package cnc_ui

import core "cnc:cnc_core"
import sdl "vendor:sdl3"

test_key :: proc(host: ^Surface, key: core.Key) {
	code: sdl.Keycode
	#partial switch key {
	case .Tab: code = sdl.K_TAB
	case .Enter: code = sdl.K_RETURN
	case .Left: code = sdl.K_LEFT
	case .Right: code = sdl.K_RIGHT
	}
	event: sdl.Event
	event.key = {commonEvent = {type = .KEY_DOWN}, windowID = sdl.WindowID(host.id), key = code}
	_ = sdl.PushEvent(&event)
}
test_text :: proc(host: ^Surface) -> bool {
	if !sdl.TextInputActive(host.window) { return false }
	event: sdl.Event
	event.edit = {commonEvent = {type = .TEXT_EDITING}, windowID = sdl.WindowID(host.id), text = "é", start = 0}
	_ = sdl.PushEvent(&event)
	event.text = {commonEvent = {type = .TEXT_INPUT}, windowID = sdl.WindowID(host.id), text = "Café"}
	return sdl.PushEvent(&event)
}
test_resize :: proc(host: ^Surface,w,h: i32) -> bool { return sdl.SetWindowSize(host.window,w,h) }
