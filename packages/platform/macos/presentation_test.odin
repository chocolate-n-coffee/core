package cnc_ui

import "core:testing"
import "core:time"
import app "cnc:application"
import theme "cnc:cnc_theme"
import core "cnc:cnc_core"
import rendering "cnc:domain/rendering"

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
		cnc_test_overlay :: proc(canvas:rawptr) -> bool ---
		cnc_test_glass :: proc(canvas: rawptr) -> bool ---
		cnc_test_stall_drawable :: proc() ---
		cnc_test_snapshot :: proc(canvas: rawptr) -> bool ---
		cnc_test_arm_worker :: proc() ---
		cnc_test_worker :: proc() -> bool ---
		cnc_test_batches :: proc() -> bool ---
		cnc_test_pixels :: proc() -> bool ---
		cnc_test_label_reuse :: proc(canvas: rawptr) -> bool ---
	}

	@(test)
	overlay_reuses_content_and_releases_omitted_layers :: proc(t:^testing.T) {
		canvas: Canvas
		if !testing.expect(t,init_canvas(&canvas,nil)) { return }
		defer destroy_canvas(&canvas)
		testing.expect(t,cnc_test_overlay(canvas.handle))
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
		testing.expect(t,cnc_test_batches())
	}

	@(test)
	occlusion_coalesces_redraws_until_visible :: proc(t: ^testing.T) {
		Probe :: struct {
			host: ^Surface,
			frames: int,
			hidden, pending, resumed: bool,
		}
		p: Probe
		ok := run_surface({title="Window visibility",width=320,height=160,animated=true,user=&p,
			ready=proc(user: rawptr,h: ^Surface) {
				(cast(^Probe)user).host=h
				_ = schedule_surface_timer(h,3*time.Second,proc(host: ^Surface,_: rawptr) { close_surface(host) })
			},
			frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
				probe := cast(^Probe)user
				probe.frames += 1
				fill(c,r,rgb(50,100,180))
				if probe.frames==1 {
					_ = schedule_surface_timer(probe.host,0,proc(h: ^Surface,data: rawptr) {
						cnc_test_visible(h.window,false)
						_ = schedule_surface_timer(h,100*time.Millisecond,proc(host: ^Surface,ptr: rawptr) {
							(cast(^Probe)ptr).hidden = host.occluded
							for _ in 0..<8 { request_redraw(host) }
							_ = schedule_surface_timer(host,100*time.Millisecond,proc(window: ^Surface,u: rawptr) {
								q := cast(^Probe)u
								q.pending = window.dirty && q.frames==1
								cnc_test_visible(window.window,true)
							},ptr)
						},data)
					},probe)
				} else {
					probe.resumed = !probe.host.occluded && c.metal
					close_surface(probe.host)
				}
			}})
		testing.expect(t,ok)
		testing.expect(t,p.hidden)
		testing.expect(t,p.pending)
		testing.expect(t,p.resumed)
		testing.expect_value(t,p.frames,2)
	}

	@(test)
	stalled_drawable_paints_and_recovers :: proc(t: ^testing.T) {
		Probe :: struct {
			host: ^Surface,
			start, first_snapshot: u64,
			snapshots: int,
			covered, recovered, cleared: bool,
		}
		p: Probe
		ok := run_surface({title="Drawable recovery",width=320,height=160,animated=true,user=&p,
			ready=proc(user: rawptr,h: ^Surface) { (cast(^Probe)user).host=h },
			frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
				probe := cast(^Probe)user
				fill(c,r,rgb(50,100,180))
				if probe.recovered {
					probe.cleared = !cnc_test_snapshot(c.handle)
					close_surface(probe.host)
					return
				}
				if probe.start==0 {
					if !c.metal { request_redraw(probe.host); return }
					cnc_test_stall_drawable()
					probe.start = ticks_ns()
				} else if !c.metal {
					if probe.snapshots==0 { probe.first_snapshot = ticks_ns()-probe.start }
					probe.snapshots += 1
					probe.covered ||= cnc_test_snapshot(c.handle)
				} else {
					probe.recovered = true
				}
				if ticks_ns()-probe.start > 3_000_000_000 { close_surface(probe.host); return }
				request_redraw(probe.host)
			}})
		testing.expect(t,ok && p.covered && p.recovered && p.cleared)
		testing.expect(t,p.snapshots>1 && p.first_snapshot<250_000_000)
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
			ok := run_surface({title="Pending drawable",width=320,height=160,animated=true,user=&probe,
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
		ok := run_surface({title="Adaptive",width=320,height=160,user=&probe,
			ready=proc(user: rawptr,h: ^Surface) { (cast(^Probe)user).host=h },
			frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
				p := cast(^Probe)user
				p.draws += 1
				if p.draws==1 { p.snapshot = !c.metal }
				p.metal ||= c.metal
				fill(c,r,rgb(180,50,12))
				// Only the second batch can produce the bright pixels.
				for i in 0..<16 {
					text(c,"A",f32(i)*16,28,16,rgb(255,u8(i),0))
				}
				set_clip(c,{0,0,30,26})
				text(c,"Café",5,4,18,rgb(255,255,255))
				clear_clip(c)
				text(c,"Record 0123",16,60,16,rgb(0,255,0))
				text(c,"99",16,90,16,rgb(0,255,0))
				port: app.Canvas
				bind_canvas(&port,c)
				port->continuous_rect({200,80,40,10},999,2,{255,0,0,255})
				if p.metal || p.draws>15 { close_surface(p.host) } else { request_redraw(p.host) }
			}})
		testing.expect(t,ok && probe.snapshot && probe.metal)
		testing.expect(t,cnc_test_pixels())
	}
}

when #config(CNC_GPU_SMOKE,false) {
	@(test)
	dense_snapshot_under_pressure_promotes_on_next_draw :: proc(t: ^testing.T) {
		Probe :: struct { host: ^Surface, draws: int, paths: [3]bool, worker:bool }
		probe: Probe
		cnc_test_arm_worker()
		ok := run_surface({title="Dense snapshot",width=320,height=160,user=&probe,
			ready=proc(user: rawptr,h: ^Surface) { (cast(^Probe)user).host=h },
			frame=proc(user: rawptr,c: ^Canvas,r: Rect) {
				p := cast(^Probe)user
				p.paths[p.draws] = c.metal
				p.draws += 1
				if p.draws == 1 {
					// Inject a known frame budget sample after the snapshot.
					_ = schedule_surface_timer(p.host,0,proc(h: ^Surface,_: rawptr) {
						rendering.observe(&h.policy,{commands=canvas_batch_count(&h.canvas),
							raster_ns=9_000_000,refresh_hz=60},ticks_ms())
					})
					for i in 0..<500 {
						fill(c,{f32(i%50)*5,f32(i/50)*5,4,4},rgb(100,50,0))
					}
				} else {
					fill(c,r,rgb(180,50,12))
				}
				if p.draws == 3 {
					// Block app dispatch on the following turn. The committed frame
					// must still finish without a callback to this thread.
					_ = schedule_surface_timer(p.host,0,proc(h:^Surface,data:rawptr) {
						(cast(^Probe)data).worker=cnc_test_worker()
						close_surface(h)
					},p)
				} else { request_redraw(p.host) }
			}})
		testing.expect(t,ok && probe.draws==3)
		testing.expect(t,probe.worker)
		testing.expect_value(t,probe.paths,[3]bool{false,true,true})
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

when #config(CNC_CORNER_PREVIEW,false) {
	@(test)
	nested_sidebar_corners :: proc(t:^testing.T) {
		c: Canvas
		testing.expect(t,init_canvas(&c,nil))
		defer destroy_canvas(&c)
		port: app.Canvas
		for scale in 1..=2 {
			testing.expect(t,begin_canvas(&c,nil,480,132,f32(scale),false))
			bind_canvas(&port,&c)
			fill(&c,{0,0,480,132},rgb(15,16,20))
			for col in 0..<2 {
				x := 12+236*f32(col)
				text(&c,"Circular" if col==0 else "Continuous",x,8,15,rgb(230,233,240))
				for row in 0..<3 {
					bounds := Rect{x,36,220,71}
					radius := f32(12)
					color := rgb(43,45,53)
					if row>0 {
						bounds={x+6,42+30*f32(row-1),208,29}
						radius=8
						color=rgb(46,103,192) if row==1 else rgb(68,71,81)
					}
					if col==0 { fill_rounded(&c,bounds,radius,color) }
					else { port->continuous_rect(bounds,radius,0,theme.Color(color)) }
					if row>0 { text(&c,"Selected" if row==1 else "Hovered",x+18,bounds.y+5,14,rgb(252,252,254)) }
				}
			}
			testing.expect(t,cnc_finish(c.handle))
			testing.expect(t,cnc_png(c.handle,"docs/corners-1x.png" if scale==1 else "docs/corners-2x.png"))
		}
	}
}
