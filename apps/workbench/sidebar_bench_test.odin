#+build darwin
package main

import "core:fmt"
import "core:slice"
import "core:testing"
import "core:time"
import app "cnc:cnc_app"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

when #config(CNC_SIDEBAR_BENCH,false) {
	foreign {
		cnc_sidebar_input :: proc(step:i32) ---
		cnc_sidebar_frame :: proc(width:f32,target:bool) ---
		cnc_sidebar_status :: proc() -> i32 ---
	}

	Sidebar_Probe :: struct {
		host: ^ui.Surface,
		step, frames: int,
		pending, finished: bool,
		x,y: f32,
		costs: [512]u64,
	}

	advance_sidebar :: proc(h:^ui.Surface,data:rawptr) {
		p := cast(^Sidebar_Probe)data
		status := cnc_sidebar_status()
		if status <= 0 {
			// A discarded target cannot complete the transition. Repaint
			// without restarting the input clock and count it in the trace.
			if status < 0 { ui.request_redraw(h) }
			_ = ui.schedule_surface_timer(h,time.Millisecond,advance_sidebar,p)
			return
		}
		if p.step==20 { p.finished=true; ui.close_surface(h); return }
		// Vary input phase within one 60 Hz refresh interval.
		_ = ui.schedule_surface_timer(h,time.Duration((7*p.step)%17)*time.Millisecond,send_sidebar_input,p)
	}

	send_sidebar_input :: proc(h:^ui.Surface,data:rawptr) {
		p := cast(^Sidebar_Probe)data
		cnc_sidebar_input(i32(p.step+1))
		if p.step%4==0 || p.step%4==3 {
			_ = h.app.input(h.app.user,{kind=.Down,x=p.x,y=p.y})
			_ = h.app.input(h.app.user,{kind=.Up,x=p.x,y=p.y})
		} else {
			_ = h.app.native(h.app.user,h,{kind=.Key_Down,keycode='b',modifiers={.Super}})
		}
		p.step += 1
		p.pending = false
		ui.request_redraw(h)
	}

	// Wait for each target width without forcing extra animation frames.
	@(test)
	cycle_sidebar :: proc(t: ^testing.T) {
		probe: Sidebar_Probe
		spec := workbench()
		spec.initial,_ = gallery_update(spec.initial,demo(.Show))
		spec.user,spec.window_name,spec.animate,spec.effect = &probe,nil,nil,nil
		spec.view_menu,spec.tray = false,false
		spec.width,spec.height = 1080,720
		spec.ready = proc(user:rawptr,h:^ui.Surface,_:^state.Actor(Snapshot,Message,int)) {
			(cast(^Sidebar_Probe)user).host = h
			_ = ui.schedule_surface_timer(h,20*time.Second,proc(h:^ui.Surface,_:rawptr){ ui.close_surface(h) })
		}
		spec.inspect_frame = proc(user:rawptr,profile:app.Frame_Profile,nodes:[]app.Semantic_Node) {
			p := cast(^Sidebar_Probe)user
			if len(nodes)==0 { return }
			phase := p.step%4
			widths := [4]f32{230,56,0,56}
			target := nodes[0].bounds.x == widths[phase]
			cnc_sidebar_frame(nodes[0].bounds.x,target)
			if p.pending { return }
			if p.step>4 && p.frames<len(p.costs) {
				p.costs[p.frames] = u64(profile.layout_ns+profile.paint_ns)
				p.frames += 1
			}
			if !target { return }
			if phase==0 || phase==3 {
				label := "Collapse sidebar" if phase==0 else "Expand sidebar"
				found := false
				for n in nodes {
					if n.actionable && n.label==label {
						p.x,p.y = n.clip.x+n.clip.w/2,n.clip.y+n.clip.h/2
						found = true
						break
					}
				}
				if !found { return }
			}
			p.pending = true
			_ = ui.schedule_surface_timer(p.host,time.Millisecond,advance_sidebar,p)
		}
		testing.expect(t,app.run(spec))
		testing.expect_value(t,probe.step,20)
		testing.expect(t,probe.finished)
		if testing.expect(t,probe.frames>0) {
			slice.sort(probe.costs[:probe.frames])
			fmt.printf("Sidebar layout + paint, %d frames, p50 %.3f ms, p95 %.3f ms\n",probe.frames,
				f64(probe.costs[(probe.frames-1)/2])/1e6,f64(probe.costs[(probe.frames*95-1)/100])/1e6)
		}
	}
}
