package cnc_ui

import "core:c"
import "core:math"
import "core:strings"
import sdl "vendor:sdl3"

// Query the current OS appearance on the UI thread. Changes are also
// delivered as Theme_Changed events to all open surfaces.
surface_system_theme :: proc() -> System_Theme {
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

// Enable committed text and composition events for a window, or stop them
// when the editing control loses focus. Call on the UI thread.
surface_set_text_input :: proc(host: ^Surface, enabled: bool) -> bool {
	if host == nil { return false }
	if enabled == sdl.TextInputActive(host.window) { return true }
	if enabled { return sdl.StartTextInput(host.window) }
	return sdl.StopTextInput(host.window)
}

// Place the IME window near the caret. Both the rectangle and horizontal
// offset from its left edge are in the same logical units as the viewport.
surface_set_text_input_area :: proc(host: ^Surface, bounds: Rect, cursor_offset: f32 = 0) -> bool {
	if host == nil { return false }
	host.ime_area = bounds
	host.ime_cursor = cursor_offset
	return apply_surface_text_area(host)
}

@(private)
apply_surface_text_area :: proc(host: ^Surface) -> bool {
	bounds, exists := host.ime_area.?
	if !exists { return true }
	ratio := 1 / surface_window_to_logical(host)
	x, y := math.floor(bounds.x * ratio), math.floor(bounds.y * ratio)
	rect := sdl.Rect{c.int(x), c.int(y),
		c.int(max(0, math.ceil((bounds.x + bounds.w) * ratio) - x)),
		c.int(max(0, math.ceil((bounds.y + bounds.h) * ratio) - y))}
	cursor := c.int(math.round((bounds.x + host.ime_cursor) * ratio - x))
	return sdl.SetTextInputArea(host.window, &rect, cursor)
}
