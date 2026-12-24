package cnc_ui

import desktop "cnc:platform/sdl"

ticks_ms :: desktop.ticks_ms
ticks_ns :: desktop.ticks_ns
KEY_F12 :: desktop.KEY_F12
Tray :: desktop.Tray
destroy_tray :: desktop.destroy_tray

surface_refresh_rate :: proc(host: ^Surface) -> f32 {
	return desktop.surface_refresh_rate(host.window)
}

install_tray :: proc(host: ^Surface, title: cstring) -> Tray {
	return desktop.install_tray(host.window,title)
}
