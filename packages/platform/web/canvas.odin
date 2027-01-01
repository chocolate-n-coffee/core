#+build js
package browser

import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

foreign import browser "cnc"
@(default_calling_convention="c")
foreign browser {
	box :: proc(x,y,w,h,radius,stroke: f32,rgba: u32) ---
	clip :: proc(x,y,w,h: f32) ---
	label :: proc(ptr: rawptr,n: int,x,y,size,width,height: f32,rgba: u32,wrap,paint: bool,face: int) -> f32 ---
	textarea_rows :: proc(p: rawptr,n:int,width,size,h:f32,face:int) -> int ---
	edit :: proc(enabled: bool) ---
	caret :: proc(x,y: f32) ---
	effect :: proc(command: int) ---
}

canvas :: proc() -> app.Canvas {
	return {
		scale=1,
		textarea_rows=proc(s:string,width,size,h:f32,face:core.Typeface) -> int {
			return textarea_rows(raw_data(s),len(s),width,size,h,int(face))
		},
		fill=proc(_: ^app.Canvas,r: core.Rect,c: theme.Color) { box(r.x,r.y,r.w,r.h,0,0,transmute(u32)c) },
		fill_rounded=proc(_: ^app.Canvas,r: core.Rect,d: f32,c: theme.Color) { box(r.x,r.y,r.w,r.h,d,0,transmute(u32)c) },
		stroke_rect=proc(_: ^app.Canvas,r: core.Rect,d: f32,c: theme.Color) { box(r.x,r.y,r.w,r.h,0,d,transmute(u32)c) },
		set_clip=proc(_: ^app.Canvas,r: core.Rect) { clip(r.x,r.y,r.w,r.h) },
		clear_clip=proc(_: ^app.Canvas) { clip(0,0,-1,-1) },
		text_width=proc(_: ^app.Canvas,s: string,size: f32,face: core.Typeface) -> f32 {
			return label(raw_data(s),len(s),0,0,size,0,0,0,false,false,int(face))
		},
		line_height=proc(_: ^app.Canvas,size: f32,face: core.Typeface) -> f32 { return size*1.3 },
		text=proc(_: ^app.Canvas,s: string,x,y,size: f32,c: theme.Color,w: f32,face: core.Typeface) {
			_ = label(raw_data(s),len(s),x,y,size,w,1e6,transmute(u32)c,false,true,int(face))
		},
		measure_wrapped=proc(_: ^app.Canvas,s: string,size,w: f32,face: core.Typeface) -> core.Size {
			return {w,label(raw_data(s),len(s),0,0,size,w,0,0,true,false,int(face))}
		},
		draw_wrapped=proc(_: ^app.Canvas,s: string,r: core.Rect,size: f32,c: theme.Color,face: core.Typeface) {
			_ = label(raw_data(s),len(s),r.x,r.y,size,r.w,r.h,transmute(u32)c,true,true,int(face))
		},
	}
}

buffer: [8192]byte

services :: proc() -> app.Services {
	return {
		set_text_input=proc(_: ^app.Services,enabled: bool) -> bool { edit(enabled); return true },
		set_text_area=proc(_: ^app.Services,r: core.Rect) -> bool { caret(r.x,r.y); return true },
	}
}

@(export)
input_buffer :: proc "c" () -> rawptr { return &buffer[0] }

input_text :: proc(n: int) -> string { return string(buffer[:clamp(n,0,len(buffer))]) }

dispatch :: proc(session: ^app.Session($M),kind: int,x,y,dy: f32,key,mods,n: int) -> bool {
	if kind<0 || kind>11 || key<0 || key>int(core.Key.Z) { return false }
	e := core.Native_Event{kind=core.Native_Event_Kind(kind),x=x,y=y,dy=dy,key=core.Key(key),
		button=.Right if mods&8!=0 else .Left,text=input_text(n)}
	if mods&1!=0 { e.modifiers |= {.Shift} }
	if mods&2!=0 { e.modifiers |= {.Super,.Control} }
	if mods&4!=0 { e.buttons |= {.Left} }
	if app.native_session(session,e) { return true }
	input := core.Input{x=x,y=y,wheel=dy,key=e.key,shift=mods&1!=0}
	#partial switch e.kind {
	case .Pointer_Down: input.kind = .Down
	case .Pointer_Up: input.kind = .Up
	case .Pointer_Move: input.kind = .Move
	case .Pointer_Leave: input.kind = .Leave
	case .Scroll: input.kind = .Wheel
	case .Key_Down: input.kind = .Key
	case: return false
	}
	return app.input_session(session,input)
}

// Both the gallery and standalone host use this same presentation ABI.
foreign browser {
	node :: proc "c" (id,parent: u64, kind,hint: int, x,y,w,h,cx,cy,cw,ch,size,value: f32,
		label: rawptr,n: int, placeholder: rawptr,pn: int, flags: int, step: f32, limit: int,
		fill,ink,border: u32, radius: f32, help: rawptr,hn: int,face:int,line:f32,menu,active:u64,shadow:u32,elevation,border_width:f32,identity:rawptr,identity_len:int,divider_thickness:f32) -> bool ---
}

presenter :: proc($M: typeid) -> proc(app.Surface_Node(M)) -> bool {
	return proc(info: app.Surface_Node(M)) -> bool {
		item,r,clip := info.item,info.bounds,info.clip
		flags := int(info.enabled) | int(item.selected)<<1 | int(item.multiline)<<2 |
			int(item.paint!=nil)<<3 | int(item.wrap)<<4 | int(info.modal)<<5 |
			int(info.shade)<<6 | int(info.blocked)<<7 | int(info.popup)<<8 |
			int(item.box.scroll)<<9 | int(item.on_reorder!=nil)<<10 |
			int(item.on_context!=nil)<<11 | int(item.code)<<12 |
			int(item.icons.leading!=nil || item.icons.trailing!=nil)<<13 |
			int(len(item.children)>0)<<14 | int(item.min_rows>0)<<15 |
			int(item.move_focus)<<17 | int(item.has_focus)<<20 | int(item.panel!=nil)<<18
		style:=item.panel.? or_else theme.Panel_Style{}
		flags |= int(style.clip)<<19
		menu,active:u64
		if list:=item.suggestions; list!=nil { menu,active=u64(list.menu),u64(list.active) }
		return node(u64(info.id),u64(info.parent),int(item.kind),int(item.surface_hint),
			r.x,r.y,r.w,r.h,clip.x,clip.y,clip.w,clip.h,item.font_size,item.value,
			raw_data(item.label),len(item.label),raw_data(item.placeholder),len(item.placeholder),
			flags,item.step,item.digit_limit,transmute(u32)info.look.fill,transmute(u32)info.look.ink,
			transmute(u32)info.look.border,info.look.radius,raw_data(item.hint),len(item.hint),int(item.face),item.line_height,menu,active,
			transmute(u32)style.shadow,style.elevation,style.border_width,raw_data(item.integration_id),len(item.integration_id),info.divider_thickness)
	}
}

action :: proc(session: ^app.Session($M), id: core.ID, n: int, value: f32) -> bool {
	if n == -3 { return app.surface_focus(session,id) }
	if n == -2 { return app.set_control_value(session,id,value) }
	if n == -1 { return app.click(session,id) }
	return app.replace_text(session,id,input_text(n))
}
