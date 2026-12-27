package cnc_ui

import theme "cnc:cnc_theme"
import app "cnc:application"
import core "cnc:cnc_core"
import NS "vendor:darwin/AppKit"

FONT :: #load("assets/AtkinsonHyperlegible-Regular.ttf")
Canvas :: struct {
	handle: rawptr,
	scale: f32,
	metal, waiting: bool,
	frame: u64,
}

foreign {
	cnc_canvas :: proc(font: rawptr,n: int,secondary: rawptr,m: int) -> rawptr ---
	cnc_begin :: proc(c: rawptr, window: ^NS.Window, w,h,scale: f32, gpu,animated: bool) -> i32 ---
	cnc_finish :: proc(c: rawptr) -> bool ---
	cnc_png :: proc(c: rawptr, path: cstring) -> bool ---
	cnc_clip :: proc(c: rawptr,x,y,w,h: f32) ---
	cnc_rect :: proc(c: rawptr,x,y,w,h,radius,stroke: f32,color: u32) ---
	cnc_text :: proc(c: rawptr,p: rawptr,n: int,secondary: bool,size,x,y,width,height,spacing: f32,
		color: u32,wrap,paint: bool,w,h: ^f32) ---
	cnc_begin_glass :: proc(c: rawptr,x,y,w,h,radius: f32,color: u32) -> bool ---
	cnc_end_glass :: proc(c: rawptr) ---
	cnc_count :: proc(c: rawptr) -> int ---
	cnc_replay :: proc(c: rawptr,first,end: int) -> bool ---
}

init_canvas :: proc(c: ^Canvas, secondary: []byte) -> bool {
	c.handle = cnc_canvas(raw_data(FONT),len(FONT),raw_data(secondary),len(secondary))
	return c.handle!=nil
}
destroy_canvas :: proc(c: ^Canvas) { cnc_release(c.handle); c^ = {} }
begin_canvas :: proc(c: ^Canvas, window: ^NS.Window, w,h,scale: f32, gpu: bool, animated := false) -> bool {
	mode := cnc_begin(c.handle,window,w,h,scale,gpu,animated)
	if mode<0 { return false }
	c.waiting = mode==2
	if c.waiting { return true }
	c.scale,c.metal = scale,mode==1
	c.frame += 1
	return true
}
canvas_batch_count :: proc(c: ^Canvas) -> int { return cnc_count(c.handle) }
bind_canvas :: proc(target: ^app.Canvas, canvas: ^Canvas) {
	target.user,target.scale = canvas,canvas.scale
	target.begin_glass = proc(port: ^app.Canvas, r: core.Rect, radius: f32, color: theme.Color) -> bool {
		return cnc_begin_glass((cast(^Canvas)port.user).handle,r.x,r.y,r.w,r.h,radius,transmute(u32)color)
	}
	target.end_glass = proc(port: ^app.Canvas) { cnc_end_glass((cast(^Canvas)port.user).handle) }
	target.begin_paint = proc(port: ^app.Canvas, span: ^core.Paint_Span, reuse: bool) -> bool {
		c := cast(^Canvas)port.user
		first := cnc_count(c.handle)
		ok := reuse && span.frame+1==c.frame && span.generation==u64(transmute(u32)c.scale) &&
		      cnc_replay(c.handle,span.first,span.end)
		span^ = {frame=c.frame, generation=u64(transmute(u32)c.scale), first=first, end=cnc_count(c.handle)}
		return ok
	}
	target.end_paint = proc(port: ^app.Canvas, span: ^core.Paint_Span) {
		span.end = cnc_count((cast(^Canvas)port.user).handle)
	}
}
fill :: proc(c: ^Canvas, r: Rect, color: Color) { fill_rounded(c,r,0,color) }
fill_rounded :: proc(c: ^Canvas,r: Rect,radius: f32,color: Color) {
	cnc_rect(c.handle,r.x,r.y,r.w,r.h,radius,0,transmute(u32)color)
}
stroke_rect :: proc(c: ^Canvas,r: Rect,width: f32,color: Color) {
	if width>0 { cnc_rect(c.handle,r.x,r.y,r.w,r.h,0,width,transmute(u32)color) }
}
set_clip :: proc(c: ^Canvas,r: Rect) { cnc_clip(c.handle,r.x,r.y,r.w,r.h) }
clear_clip :: proc(c: ^Canvas) { cnc_clip(c.handle,0,0,-1,-1) }

@(private)
layout_text :: proc(c: ^Canvas,s: string,r: Rect,size: f32,face: Typeface,wrap,paint: bool,
	color := Color{}, spacing := f32(0)) -> (result: core.Size) {
	cnc_text(c.handle,raw_data(s),len(s),face==.Secondary,size,r.x,r.y,r.w,r.h,spacing,
		transmute(u32)color,wrap,paint,&result.w,&result.h)
	return
}
text_width :: proc(c: ^Canvas,value: string,size: f32,face := Typeface.UI) -> f32 {
	return layout_text(c,value,{},size,face,false,false).w
}
line_height :: proc(c: ^Canvas,size: f32,face := Typeface.UI) -> f32 {
	return layout_text(c,"",{},size,face,false,false).h
}
text :: proc(c: ^Canvas,value: string,x,y,size: f32,color: Color,width := f32(1e9),face := Typeface.UI) {
	_ = layout_text(c,value,{x,y,width,1e9},size,face,false,true,color)
}
measure_wrapped :: proc(c: ^Canvas,value: string,size,width: f32,face := Typeface.UI) -> core.Size {
	return layout_text(c,value,{w=width},size,face,true,false)
}
draw_wrapped :: proc(c: ^Canvas,value: string,bounds: Rect,size: f32,color: Color,face := Typeface.UI) {
	_ = layout_text(c,value,bounds,size,face,true,true,color)
}
paragraph :: proc(c: ^Canvas,value: string,bounds: Rect,size,line_height: f32,color: Color,
	paint := true,face := Typeface.UI) -> f32 {
	return layout_text(c,value,bounds,size,face,true,paint,color,line_height).h
}

Offscreen :: struct {canvas: Canvas, width,height: i32}
init_offscreen :: proc(t: ^Offscreen,w,h: i32,font: []byte) -> bool {
	if !init_canvas(&t.canvas,font) { return false }
	t.width,t.height = w,h
	if begin_canvas(&t.canvas,nil,f32(w),f32(h),1,false) { return true }
	destroy_canvas(&t.canvas)
	return false
}
destroy_offscreen :: proc(t: ^Offscreen) { destroy_canvas(&t.canvas) }
present_offscreen :: proc(t: ^Offscreen) -> bool {
	return cnc_finish(t.canvas.handle) && begin_canvas(&t.canvas,nil,f32(t.width),f32(t.height),1,false)
}
save_offscreen :: proc(t: ^Offscreen,path: cstring) -> bool { return cnc_png(t.canvas.handle,path) }
