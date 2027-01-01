package cnc_ui

import rendering "cnc:domain/rendering"
import core "cnc:cnc_core"

KEY_F12 :: u32(0xf70f)

// Host-only events follow the native input kinds in view.h.
@(private)
WINDOW_OCCLUDED :: 23
@(private)
WINDOW_REVEALED :: 24

@(private)
Mac_Input :: struct {
	kind,key,scan,mods,button,clicks,repeat,start,length: i32,
	x,y,dx,dy: f32,
	text: cstring,
}

@(private)
receive_input :: proc "c" (user: rawptr, i: ^Mac_Input) -> bool {
	host := cast(^Surface)user
	context = host.ctx
	if host.closing { return false }
	if i.kind == WINDOW_OCCLUDED || i.kind == WINDOW_REVEALED {
		visible := i.kind == WINDOW_REVEALED
		if rendering.visibility(&host.schedule,visible) {
			if visible { cnc_wake() }
			else {
				host.canvas.waiting = false
				cnc_wait_for_layout(host.window,false)
			}
		}
		return true
	}
	if i.kind == 22 { // QueryDivider
		return host.buttons == {.Left} && host.app.dragging_divider != nil && host.app.dragging_divider(host.app.user)
	}
	if i.kind == 21 { request_redraw(host); return true }
	e := Native_Event{kind=Native_Event_Kind(i.kind), window=host.id, timestamp_ns=ticks_ns(),
		x=i.x,y=i.y,dx=i.dx,dy=i.dy, keycode=u32(i.key), scancode=u32(i.scan),
		repeat=i.repeat!=0, start=i.start, length=i.length, clicks=u8(i.clicks)}
	if i.text != nil { e.text = string(i.text) }
	if i.mods&1!=0 { e.modifiers |= {.Caps_Lock} }
	if i.mods&2!=0 { e.modifiers |= {.Shift} }
	if i.mods&4!=0 { e.modifiers |= {.Control} }
	if i.mods&8!=0 { e.modifiers |= {.Alt} }
	if i.mods&16!=0 { e.modifiers |= {.Super} }
	if i.button>0 && i.button<=5 {
		e.button = core.Mouse_Button(i.button)
		if e.kind == .Pointer_Down { host.buttons |= {e.button} }
		if e.kind == .Pointer_Up { host.buttons &~= {e.button} }
	}
	if e.kind == .Focus_Lost { host.buttons = {} }
	e.buttons = host.buttons
	if e.kind == .Theme_Changed { e.theme = surface_system_theme(); request_redraw(host) }
	if e.kind == .Scale_Changed { e.scale = surface_scale(host); request_redraw(host) }
	switch e.keycode {
	case 9,25: e.key = .Tab
	case 3,13: e.key = .Enter
	case 32: e.key = .Space
	case 27: e.key = .Escape
	case 0xf700: e.key = .Up
	case 0xf701: e.key = .Down
	case 0xf702: e.key = .Left
	case 0xf703: e.key = .Right
	case 127,8: e.key = .Backspace
	case 0xf728: e.key = .Delete
	case 0xf729: e.key = .Home
	case 0xf72b: e.key = .End
	case 0xf72c: e.key = .Page_Up
	case 0xf72d: e.key = .Page_Down
	case 'a': e.key = .A
	case 'c': e.key = .C
	case 'v': e.key = .V
	case 'x': e.key = .X
	case 'z': e.key = .Z
	case '1': e.key = .One
	case '2': e.key = .Two
	case '3': e.key = .Three
	}
	spec := &host.app
	if spec.native != nil && spec.native(spec.user,host,e) { request_redraw(host); return true }
	if e.kind == .Close_Requested { close_surface(host); return true }
	if event,ok := legacy_surface_input(e).?; ok && spec.input!=nil && spec.input(spec.user,event) {
		request_redraw(host)
		return true
	}
	return false
}
