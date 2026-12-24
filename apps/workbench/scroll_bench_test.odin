#+build !js
package main

import "core:fmt"
import "core:slice"
import "core:testing"
import app "cnc:cnc_app"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

when #config(CNC_SCROLL_BENCH,false) {
	Scroll_Probe :: struct {
		host: ^ui.Surface,
		last: u64,
		count: int,
		intervals: [120]u64,
		first, last_row: string,
	}

	// Measure complete frame intervals, including presentation backpressure.
	// Feed logical wheel input through the same session as desktop events.
	@(test)
	scroll_records :: proc(t: ^testing.T) {
		probe: Scroll_Probe
		spec := workbench()
		spec.user,spec.window_name,spec.animate,spec.effect = &probe,nil,nil,nil
		spec.view_menu,spec.tray,spec.accessibility = false,false,false
		spec.render_mode = .GPU
		spec.ready = proc(user: rawptr,host: ^ui.Surface,_: ^state.Actor(Snapshot,Message,int)) {
			(cast(^Scroll_Probe)user).host = host
		}
		spec.inspect_frame = proc(user: rawptr,_: app.Frame_Profile,nodes: []app.Semantic_Node) {
			p := cast(^Scroll_Probe)user
			now := ui.ticks_ns()
			if p.count>=10 { p.intervals[p.count-10] = now-p.last }
			p.last = now
			p.count += 1
			if p.count==1 || p.count==130 {
				for node in nodes {
					if node.kind==.Button && len(node.label)>=7 && node.label[:7]=="Record " {
						if p.count==1 { p.first = fmt.aprintf("%s",node.label) }
						else { p.last_row = fmt.aprintf("%s",node.label) }
						break
					}
				}
			}
			if p.count==130 { ui.close_surface(p.host); return }
			_ = ui.schedule_surface_timer(p.host,0,proc(host: ^ui.Surface,_: rawptr) {
				_ = host.app.input(host.app.user,{kind=.Wheel,x=320,y=240,wheel=64})
				ui.request_redraw(host)
			})
		}
		testing.expect(t,app.run(spec))
		defer delete(probe.first)
		defer delete(probe.last_row)
		testing.expect(t,probe.count==130 && probe.first!="" && probe.last_row!="" && probe.first!=probe.last_row)
		slice.sort(probe.intervals[:])
		fmt.printf("Scroll %s to %s, p50 %.2f ms, p95 %.2f ms\n",probe.first,probe.last_row,
			f64(probe.intervals[59])/1e6,f64(probe.intervals[113])/1e6)
	}
}
