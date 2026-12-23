package cnc_ui

import core "cnc:cnc_core"
import sdl "vendor:sdl3"

Native_Event :: core.Native_Event
Native_Event_Kind :: core.Native_Event_Kind
System_Theme :: core.System_Theme

@(private)
dispatch_surface_event :: proc(loop: ^Surface_Loop, event: ^sdl.Event) -> bool {
	#partial switch event.type {
	case .SYSTEM_THEME_CHANGED, .CLIPBOARD_UPDATE:
		notification := Native_Event{timestamp_ns = event.common.timestamp}
		if event.type == .SYSTEM_THEME_CHANGED {
			notification.kind = .Theme_Changed
			notification.theme = surface_system_theme()
		} else {
			notification.kind = .Clipboard_Changed
		}
		count := len(loop.windows)
		for i in 0..<count {
			surface := loop.windows[i]
			notification.window = surface.id
			deliver_native_event(surface, notification)
			if event.type == .SYSTEM_THEME_CHANGED { request_redraw(surface) }
		}
		return true
	}

	id := event_window_id(event)
	if id == 0 { return true }
	surface := find_surface(loop, id)
	if surface == nil { return true }

	#partial switch event.type {
	case .WINDOW_DISPLAY_SCALE_CHANGED, .WINDOW_PIXEL_SIZE_CHANGED:
		set_surface_minimum(surface)
		if surface.ime_area != nil { apply_surface_text_area(surface) }
		if !snapshot_current(surface) { request_redraw(surface) }
	case .WINDOW_EXPOSED, .WINDOW_RESIZED, .WINDOW_MAXIMIZED, .WINDOW_RESTORED, .WINDOW_SHOWN,
	     .WINDOW_METAL_VIEW_RESIZED, .RENDER_TARGETS_RESET:
		if !snapshot_current(surface) { request_redraw(surface) }
	case .RENDER_DEVICE_RESET:
		if !surface.app.gpu {
			destroy_canvas(&surface.canvas)
			surface.canvas = {}
			if !init_canvas(&surface.canvas, surface.renderer, surface.app.secondary_font) {
				return sdl_error("Restore canvas")
			}
		}
		request_redraw(surface)
	}

	if input, ok := translate_native_event(surface, event).?; ok {
		if deliver_native_event(surface, input) { return true }
		if input.kind == .Close_Requested {
			close_surface(surface)
		} else if surface.app.input != nil && !surface.closing {
			if legacy, eligible := legacy_surface_input(input).?; eligible {
				if surface.app.input(surface.app.user, legacy) { request_redraw(surface) }
			}
		}
	}
	return true
}

@(private)
deliver_native_event :: proc(surface: ^Surface, event: Native_Event) -> bool {
	if surface.closing || surface.app.native == nil { return false }
	if !surface.app.native(surface.app.user, surface, event) { return false }
	request_redraw(surface)
	return true
}

@(private)
event_window_id :: proc(event: ^sdl.Event) -> core.Window_ID {
	#partial switch event.type {
	case .KEY_DOWN, .KEY_UP: return core.Window_ID(event.key.windowID)
	case .TEXT_INPUT: return core.Window_ID(event.text.windowID)
	case .TEXT_EDITING: return core.Window_ID(event.edit.windowID)
	case .MOUSE_MOTION: return core.Window_ID(event.motion.windowID)
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP: return core.Window_ID(event.button.windowID)
	case .MOUSE_WHEEL: return core.Window_ID(event.wheel.windowID)
	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		return core.Window_ID(event.drop.windowID)
	case .RENDER_TARGETS_RESET, .RENDER_DEVICE_RESET, .RENDER_DEVICE_LOST:
		return core.Window_ID(event.render.windowID)
	}
	if event.type >= .WINDOW_FIRST && event.type <= .WINDOW_LAST {
		return core.Window_ID(event.window.windowID)
	}
	return 0
}

@(private)
translate_native_event :: proc(surface: ^Surface, event: ^sdl.Event) -> Maybe(Native_Event) {
	input := Native_Event{window = surface.id, timestamp_ns = event.common.timestamp}
	#partial switch event.type {
	case .MOUSE_MOTION:
		ratio := surface_window_to_logical(surface)
		input.kind = .Pointer_Move
		input.x, input.y = event.motion.x * ratio, event.motion.y * ratio
		input.dx, input.dy = event.motion.xrel * ratio, event.motion.yrel * ratio
		surface.buttons = transmute(core.Mouse_Buttons)(transmute(u32)event.motion.state << 1)
	case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
		ratio := surface_window_to_logical(surface)
		input.x, input.y = event.button.x * ratio, event.button.y * ratio
		input.button = core.Mouse_Button(event.button.button)
		input.clicks = event.button.clicks
		tracked := input.button >= .Left && input.button <= .X2
		if event.type == .MOUSE_BUTTON_DOWN {
			input.kind = .Pointer_Down
			if tracked { surface.buttons |= {input.button} }
		} else {
			input.kind = .Pointer_Up
			if tracked { surface.buttons &~= {input.button} }
		}
	case .MOUSE_WHEEL:
		ratio := surface_window_to_logical(surface)
		input.kind = .Scroll
		input.x, input.y = event.wheel.mouse_x * ratio, event.wheel.mouse_y * ratio
		direction := f32(-40) if event.wheel.direction == .FLIPPED else 40
		input.dx, input.dy = event.wheel.x * direction, event.wheel.y * -direction
	case .WINDOW_MOUSE_ENTER:
		input.kind = .Pointer_Enter
	case .WINDOW_MOUSE_LEAVE:
		input.kind = .Pointer_Leave
	case .WINDOW_FOCUS_GAINED:
		input.kind = .Focus_Gained
	case .WINDOW_FOCUS_LOST:
		input.kind = .Focus_Lost
		surface.buttons = {}
	case .WINDOW_CLOSE_REQUESTED:
		input.kind = .Close_Requested
	case .WINDOW_DISPLAY_SCALE_CHANGED:
		input.kind = .Scale_Changed
		input.scale = surface_scale(surface)
	case .KEY_DOWN, .KEY_UP:
		input.kind = .Key_Down if event.type == .KEY_DOWN else .Key_Up
		input.key = surface_key(event.key.key)
		input.keycode, input.scancode = u32(event.key.key), u32(event.key.scancode)
		input.repeat = event.key.repeat
		input.modifiers = surface_modifiers(event.key.mod)
		return input
	case .TEXT_INPUT:
		input.kind = .Text_Input
		input.text = string(event.text.text)
	case .TEXT_EDITING:
		input.kind = .Text_Editing
		input.text = string(event.edit.text)
		input.start, input.length = event.edit.start, event.edit.length
	case .DROP_BEGIN, .DROP_POSITION, .DROP_FILE, .DROP_TEXT, .DROP_COMPLETE:
		ratio := surface_window_to_logical(surface)
		input.x, input.y = event.drop.x * ratio, event.drop.y * ratio
		input.text, input.source = string(event.drop.data), string(event.drop.source)
		#partial switch event.type {
		case .DROP_BEGIN: input.kind = .Drop_Begin
		case .DROP_POSITION: input.kind = .Drop_Position
		case .DROP_FILE: input.kind = .Drop_File
		case .DROP_TEXT: input.kind = .Drop_Text
		case .DROP_COMPLETE: input.kind = .Drop_Complete
		}
	case:
		return nil
	}
	input.buttons = surface.buttons
	input.modifiers = surface_modifiers(sdl.GetModState())
	return input
}

@(private)
surface_modifiers :: proc(modifiers: sdl.Keymod) -> (result: core.Modifiers) {
	if modifiers & sdl.KMOD_SHIFT != {} { result |= {.Shift} }
	if modifiers & sdl.KMOD_CTRL != {} { result |= {.Control} }
	if modifiers & sdl.KMOD_ALT != {} { result |= {.Alt} }
	if modifiers & sdl.KMOD_GUI != {} { result |= {.Super} }
	if modifiers & sdl.KMOD_CAPS != {} { result |= {.Caps_Lock} }
	if modifiers & sdl.KMOD_NUM != {} { result |= {.Num_Lock} }
	if modifiers & sdl.KMOD_MODE != {} { result |= {.Alt_Graph} }
	return
}

@(private)
legacy_surface_input :: proc(event: Native_Event) -> Maybe(core.Input) {
	input := core.Input{x = event.x, y = event.y}
	#partial switch event.kind {
	case .Pointer_Move:
		input.kind = .Move
	case .Pointer_Down, .Pointer_Up:
		if event.button != .Left { return nil }
		input.kind = .Down if event.kind == .Pointer_Down else .Up
	case .Scroll:
		input.kind = .Wheel
		input.wheel = event.dy
	case .Pointer_Leave, .Focus_Lost:
		input.kind = .Leave
	case .Key_Down:
		if event.key == .None { return nil }
		input.kind = .Key
		input.key = event.key
		input.shift = .Shift in event.modifiers
		input.repeat = event.repeat
	case:
		return nil
	}
	return input
}

@(private)
surface_key :: proc(key: sdl.Keycode) -> core.Key {
	switch key {
	case sdl.K_TAB: return .Tab
	case sdl.K_RETURN, sdl.K_KP_ENTER: return .Enter
	case sdl.K_SPACE: return .Space
	case sdl.K_ESCAPE: return .Escape
	case sdl.K_LEFT: return .Left
	case sdl.K_RIGHT: return .Right
	case sdl.K_UP: return .Up
	case sdl.K_DOWN: return .Down
	case sdl.K_BACKSPACE: return .Backspace
	case sdl.K_DELETE: return .Delete
	case sdl.K_A: return .A
	case sdl.K_C: return .C
	case sdl.K_V: return .V
	case sdl.K_X: return .X
	case sdl.K_Z: return .Z
	case sdl.K_HOME: return .Home
	case sdl.K_END: return .End
	case sdl.K_PAGEUP: return .Page_Up
	case sdl.K_PAGEDOWN: return .Page_Down
	case sdl.K_1: return .One
	case sdl.K_2: return .Two
	case sdl.K_3: return .Three
	}
	return .None
}
