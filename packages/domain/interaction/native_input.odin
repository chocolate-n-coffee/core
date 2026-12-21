package interaction

Window_ID :: distinct u32

Modifier :: enum { Shift, Control, Alt, Super, Caps_Lock, Num_Lock, Alt_Graph }
Modifiers :: bit_set[Modifier]

Mouse_Button :: enum u8 { None, Left, Middle, Right, X1, X2 }
Mouse_Buttons :: bit_set[Mouse_Button; u32]
System_Theme :: enum { Unknown, Light, Dark }

Native_Event_Kind :: enum {
	Pointer_Move, Pointer_Down, Pointer_Up, Pointer_Enter, Pointer_Leave, Scroll,
	Key_Down, Key_Up, Text_Input, Text_Editing, Focus_Gained, Focus_Lost,
	Close_Requested, Scale_Changed, Theme_Changed, Clipboard_Changed,
	Drop_Begin, Drop_Position, Drop_File, Drop_Text, Drop_Complete,
}

// Pixel positions are in logical drawing units. Scroll deltas use positive
// values towards the right and down. The host lends text and drop source
// strings to the callback. Clone them to keep them after it returns.
Native_Event :: struct {
	kind: Native_Event_Kind,
	window: Window_ID,
	timestamp_ns: u64,
	modifiers: Modifiers,
	x, y, dx, dy: f32,
	button: Mouse_Button,
	buttons: Mouse_Buttons,
	clicks: u8,
	key: Key,
	// The platform backend's virtual and physical key codes.
	keycode, scancode: u32,
	repeat: bool,
	text, source: string,
	// The active composition selection reported by the IME, or -1 if unset.
	start, length: i32,
	scale: f32,
	theme: System_Theme,
}
