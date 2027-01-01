#+build !darwin
package sdl_desktop

import sdl "vendor:sdl3"

ticks_ms :: proc() -> u64 { return sdl.GetTicks() }
ticks_ns :: proc() -> u64 { return sdl.GetTicksNS() }

surface_refresh_rate :: proc(window: ^sdl.Window) -> f32 {
	mode := sdl.GetCurrentDisplayMode(sdl.GetDisplayForWindow(window))
	if mode == nil || mode.refresh_rate <= 0 { return 60 }
	return mode.refresh_rate
}

KEY_F12 :: u32(sdl.K_F12)

Tray :: struct {
	handle: ^sdl.Tray,
}

destroy_tray :: proc(tray: ^Tray) {
	if tray.handle != nil { sdl.DestroyTray(tray.handle) }
	tray.handle = nil
}

install_tray :: proc(window: ^sdl.Window, title: cstring) -> Tray {
	icon := sdl.CreateSurface(20,20,.RGBA8888)
	if icon == nil { return {} }
	defer sdl.DestroySurface(icon)
	_ = sdl.FillSurfaceRect(icon,nil,0)
	for rect in ([3]sdl.Rect{{2,11,4,7},{8,6,4,12},{14,2,4,16}}) {
		r := rect
		_ = sdl.FillSurfaceRect(icon,&r,sdl.MapSurfaceRGB(icon,72,136,228))
	}
	tray := sdl.CreateTray(icon,title)
	if tray == nil { return {} }
	menu := sdl.CreateTrayMenu(tray)
	if menu == nil { sdl.DestroyTray(tray); return {} }
	item := sdl.InsertTrayEntryAt(menu,-1,"Show window",sdl.TRAYENTRY_BUTTON)
	if item == nil { sdl.DestroyTray(tray); return {} }
	sdl.SetTrayEntryCallback(item,proc "c" (user: rawptr, _: ^sdl.TrayEntry) {
		window := cast(^sdl.Window)user
		_ = sdl.RestoreWindow(window)
		_ = sdl.RaiseWindow(window)
	},window)
	return {tray}
}
