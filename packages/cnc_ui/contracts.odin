package cnc_ui

import "core:c"
import core "cnc:cnc_core"

Surface_App :: struct {
	title: cstring,
	secondary_font: []byte,
	width, height: c.int,
	minimum: core.Size,
	user: rawptr,
	frame: proc(user: rawptr, canvas: ^Canvas, viewport: Rect),
	input: proc(user: rawptr, event: core.Input) -> bool,
	gpu: bool,
	adaptive, animated: bool,
	// Return true to handle the event and request a redraw. False allows
	// a matching legacy input or the default action on Close_Requested.
	native: proc(user: rawptr, host: ^Surface, event: Native_Event) -> bool,
	ready: proc(user: rawptr, host: ^Surface),
	// Called on the UI thread with the window still alive. Work delivery
	// for this window ends before stopping is called.
	stopping: proc(user: rawptr, host: ^Surface),
	// Opt in only while left drags are absolute divider positions.
	dragging_divider: proc(user: rawptr) -> bool,
}

@(private)
Surface_Loop :: struct {
	windows: [dynamic]^Surface,
	queue: ^Surface_Queue,
	timers: [dynamic]Surface_Timer,
	next_timer: Surface_Timer_ID,
	busy, stopping: bool,
}

@(private)
surface_loop_running: bool

run_surface :: proc(app: Surface_App) -> bool {
	return run_surfaces({app})
}

// Open another window in the same event loop. Call from a UI callback.
// The returned pointer is valid through the new window's stopping callback.
open_surface :: proc(host: ^Surface, app: Surface_App) -> ^Surface {
	if host == nil || host.closing || host.loop.stopping { return nil }
	return create_surface(host.loop, app)
}

// Request closure after the current callback returns.
close_surface :: proc(host: ^Surface) {
	if host != nil { host.closing = true }
}

// Coalesce redraws until the next event-loop pass. Call on the UI thread.
// For a worker, post a callback via a Surface_Mailbox.
request_redraw :: proc(host: ^Surface) {
	if host != nil && !host.closing { host.dirty = true }
}

@(private)
find_surface :: proc(loop: ^Surface_Loop, id: core.Window_ID) -> ^Surface {
	for surface in loop.windows {
		if surface.id == id && !surface.closing { return surface }
	}
	return nil
}

File_Dialog_Kind :: enum { Open_File, Save_File, Open_Folder }
File_Dialog_Status :: enum { Selected, Canceled, Failed }
File_Dialog_Filter :: struct {
	name: string,
	// File extensions separated by semicolons, or "*" for all files.
	pattern: string,
}

File_Dialog_Options :: struct {
	kind: File_Dialog_Kind,
	filters: []File_Dialog_Filter,
	location: string,
	// Allows multiple selections when opening files or folders.
	multiple: bool,
}

File_Dialog_Result :: struct {
	status: File_Dialog_Status,
	paths: []string,
	// -1 when the platform does not report a selected filter.
	filter_index: int,
	error: string,
}

File_Dialog_Done :: #type proc(host: ^Surface, data: rawptr, result: File_Dialog_Result)

Native_Event :: core.Native_Event
Native_Event_Kind :: core.Native_Event_Kind
System_Theme :: core.System_Theme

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

Color :: struct {
	r, g, b, a: u8,
}

rgb :: proc(r, g, b: u8) -> Color {
	return {r, g, b, 255}
}

Typeface :: core.Typeface
