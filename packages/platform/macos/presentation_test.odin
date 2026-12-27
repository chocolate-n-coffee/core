package cnc_ui

import "core:testing"
import app "cnc:application"
import theme "cnc:cnc_theme"
import core "cnc:cnc_core"

@(test)
draw_offscreen :: proc(t: ^testing.T) {
	target: Offscreen
	if !testing.expect(t,init_offscreen(&target,320,160,nil)) { return }
	defer destroy_offscreen(&target)
	c := &target.canvas
	testing.expect(t,text_width(c,"Café",16)>0)
	testing.expect(t,measure_wrapped(c,"a long line that should wrap",16,42).h>line_height(c,16))
	fill(c,{0,0,320,160},rgb(100,50,0))
	text(c,"Café",8,8,16,rgb(255,255,255))
	testing.expect(t,present_offscreen(&target))
}

when #config(CNC_GPU_SMOKE,false) {
	foreign {
		cnc_test_glass :: proc(canvas: rawptr) -> bool ---
		cnc_test_pixels :: proc() -> bool ---
		cnc_test_label_reuse :: proc(canvas: rawptr) -> bool ---
	}

	@(test)
	glass_tracks_clip_overlay_and_removal :: proc(t: ^testing.T) {
		canvas: Canvas
		if !testing.expect(t,init_canvas(&canvas,nil)) { return }
		defer destroy_canvas(&canvas)
		testing.expect(t,cnc_test_glass(canvas.handle))
	}

	@(test)
	label_textures_follow_visible_content :: proc(t: ^testing.T) {
		canvas: Canvas
		if !testing.expect(t,init_canvas(&canvas,nil)) { return }
		defer destroy_canvas(&canvas)
		testing.expect(t,cnc_test_label_reuse(canvas.handle))
	}

	// A zero-delay timer scheduled by another timer runs on the next pass.
	// It must run before the first GPU paint, even on a fast display.
	@(test)
	pending_drawable_allows_resize_and_close :: proc(t: ^testing.T) {
		Probe :: struct {
			host: ^Surface,
			cancel, pending, resized: bool,
			frames: int,
		}
		for cancel in ([2]bool{false,true}) {
			probe := Probe{cancel=cancel}
			ok := run_surface({title="Pending drawable",width=320,height=160,gpu=true,user=&probe,
				ready=proc(user: rawptr,h: ^Surface) {
					(cast(^Probe)user).host=h
					_ = schedule_surface_timer(h,0,proc(host: ^Surface,data: rawptr) {
						_ = schedule_surface_timer(host,0,proc(window: ^Surface,ptr: rawptr) {
							p := cast(^Probe)ptr
							p.pending = window.canvas.waiting && window.canvas.frame==0
							if p.cancel { close_surface(window); return }
							_ = test_resize(window,400,220)
							for _ in 0..<8 { request_redraw(window) }
						},data)
					},user)
				},
				frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
					p := cast(^Probe)user
					p.frames += 1
					p.resized = c.metal && c.frame==1 && r.w==400 && r.h==220
					fill(c,r,rgb(180,50,12))
					close_surface(p.host)
				}})
			testing.expect(t,ok && probe.pending)
			testing.expect_value(t,probe.frames,0 if cancel else 1)
			if !cancel { testing.expect(t,probe.resized) }
		}
	}

	@(test)
	adaptive_window_promotes :: proc(t: ^testing.T) {
		Probe :: struct {host: ^Surface, draws: int, snapshot,metal: bool}
		probe: Probe
		ok := run_surface({title="Adaptive",width=320,height=160,gpu=true,adaptive=true,user=&probe,
			ready=proc(user: rawptr,h: ^Surface) { (cast(^Probe)user).host=h },
			frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
				p := cast(^Probe)user
				p.draws += 1
				if p.draws==1 { p.snapshot = !c.metal }
				p.metal ||= c.metal
				fill(c,r,rgb(180,50,12))
				text(c,"Café",5,4,18,rgb(255,255,255))
				if p.metal || p.draws>15 { close_surface(p.host) } else { request_redraw(p.host) }
			}})
		testing.expect(t,ok && probe.snapshot && probe.metal)
		testing.expect(t,cnc_test_pixels())
	}
}

@(test)
compact_controls_at_both_scales :: proc(t:^testing.T) {
	c: Canvas
	if !testing.expect(t,init_canvas(&c,nil)) { return }
	defer destroy_canvas(&c)
	port := desktop_canvas()
	view :: proc(value:string,ctx:^app.Build_Context(int)) -> app.Widget(int) {
		picker := app.button(ctx,"Label longer than available",1)
		picker.icons = {leading=app.Icon.Add,trailing=app.Icon.Down,size=14,gap=5}
		body := app.column(ctx,{
			app.sized(app.styled(picker,.Heading),core.fixed(130),core.fixed(29)),
			app.styled(app.text(ctx,"09:42"),.Metadata),
			app.styled(app.text(ctx,"count := 42"),.Code),
			app.styled(app.textarea(ctx,value,proc(_:string)->int{return 1},min_rows=1,max_rows=7),.Message),
		})
		body.box.justify = .End
		return body
	}
	tokens := theme.LIGHT
	tokens.styles[.Message] = {size=13,line_height=20}
	tokens.styles[.Heading] = {size=15,line_height=22,weight=700}
	tokens.styles[.Metadata] = {size=12,line_height=18}
	tokens.styles[.Code] = {size=13,line_height=20,face=.Mono}
	for scale in ([]f32{1,2}) {
		session: app.Session(int)
		app.init_session(&session,{}, {},port,{})
		defer app.destroy_session(&session)
		for value in ([]string{"a","漢🙂\n\n\n\n\n\n","WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW",""}) {
			if !testing.expect(t,begin_canvas(&c,nil,160,260,scale,false)) { return }
			bind_canvas(&session.canvas,&c)
			app.draw_session(&session,value,view,tokens,{0,0,160,260})
			field := session.frame.nodes[4].layout.bounds
			testing.expect_value(t,field.y+field.h,f32(260))
			testing.expect_value(t,field.h,f32(32 if len(value)<=1 else 152))
			testing.expect_value(t,session.frame.nodes[1].layout.bounds.h,f32(29))
			testing.expect(t,cnc_finish(c.handle))
		}
	}
}
