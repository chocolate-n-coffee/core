#+build !darwin
package sdl_desktop

import "core:strings"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

// Query the current OS appearance on the UI thread. Changes are also
// delivered as Theme_Changed events to all open surfaces.
surface_system_theme :: proc() -> core.System_Theme {
	switch sdl.GetSystemTheme() {
	case .LIGHT: return .Light
	case .DARK: return .Dark
	case .UNKNOWN: return .Unknown
	}
	return .Unknown
}

// Copy UTF-8 text into the caller's allocator. Call on the UI thread.
surface_clipboard_text :: proc(allocator := context.allocator) -> (string, bool) {
	text := sdl.GetClipboardText()
	if text == nil { return "", false }
	defer sdl.free(rawptr(text))
	result, err := strings.clone(string(cstring(text)), allocator)
	return result, err == nil
}

// Write UTF-8 text to the system clipboard on the UI thread.
surface_set_clipboard_text :: proc(text: string) -> bool {
	if strings.contains_rune(text, 0) { return false }
	copy, err := strings.clone_to_cstring(text)
	if err != nil { return false }
	defer delete(copy)
	return sdl.SetClipboardText(copy)
}
