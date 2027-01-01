package cnc_ui

import NS "vendor:darwin/AppKit"
import core "cnc:cnc_core"

foreign {
	cnc_test_key :: proc(window: ^NS.Window,key: u16) ---
	cnc_test_text :: proc(window: ^NS.Window) -> bool ---
	cnc_test_visible :: proc(window: ^NS.Window, visible: bool) ---
	cnc_test_resize :: proc(window: ^NS.Window,w,h: i32) ---
}
test_key :: proc(host: ^Surface, key: core.Key) {
	#partial switch key {
	case .Tab: cnc_test_key(host.window,9)
	case .Enter: cnc_test_key(host.window,13)
	case .Left: cnc_test_key(host.window,0xf702)
	case .Right: cnc_test_key(host.window,0xf703)
	}
}
test_text :: proc(host: ^Surface) -> bool { return cnc_test_text(host.window) }
test_resize :: proc(host: ^Surface,w,h: i32) -> bool {
	cnc_test_resize(host.window,w,h)
	request_redraw(host)
	return true
}

foreign {
	cnc_test_divider :: proc(window: ^NS.Window,x,y: f32) -> bool ---
}
test_divider :: proc(host: ^Surface,x,y: f32) -> bool {
	return cnc_test_divider(host.window,x,y)
}
