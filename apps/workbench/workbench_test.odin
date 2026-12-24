#+build !js
package main

import "core:testing"
import "core:time"
import app "cnc:cnc_app"
import ui "cnc:cnc_ui"
import state "cnc:cnc_state"

when #config(CNC_WORKBENCH_SMOKE, false) {
	@(test)
	workbench_native :: proc(t: ^testing.T) {
		spec := workbench()
		spec.window_name = nil
		spec.initial.detached = true
		seen: [2]bool
		spec.user = &seen
		spec.ready = proc(_: rawptr, host: ^ui.Surface, _: ^state.Actor(Snapshot,Message,int)) {
			_ = ui.schedule_surface_timer(host, 750*time.Millisecond, proc(host: ^ui.Surface, _: rawptr) {
				ui.close_surface(host)
			})
		}
		spec.inspect_frame = proc(user: rawptr, _: app.Frame_Profile, nodes: []app.Semantic_Node) {
			for node in nodes { if node.label == "Records" { (cast(^[2]bool)user)[0] = true } }
		}
		spec.panel.inspect_frame = proc(user: rawptr, _: app.Frame_Profile, nodes: []app.Semantic_Node) {
			for node in nodes { if node.label == "Dock" { (cast(^[2]bool)user)[1] = true } }
		}
		testing.expect(t,app.run(spec))
		testing.expect(t,seen[0] && seen[1])
	}
}

when #config(CNC_WORKBENCH_SMOKE, false) {
	Gallery_Probe :: struct {
		host: ^ui.Surface,
		ref: state.Ref(Message),
		seen: int,
		pending: bool,
	}

	@(test)
	gallery_native :: proc(t: ^testing.T) {
		probe: Gallery_Probe
		spec := workbench()
		spec.user, spec.window_name, spec.effect = &probe,nil,nil
		spec.view_menu, spec.tray = false,false
		spec.initial,_ = gallery_update(spec.initial,demo(.Show))
		spec.ready = proc(user:rawptr,host:^ui.Surface,actor:^state.Actor(Snapshot,Message,int)) {
			p := cast(^Gallery_Probe)user
			p.host,p.ref = host,actor.ref
			_ = ui.schedule_surface_timer(host,15*time.Second,proc(h:^ui.Surface,_:rawptr){ ui.close_surface(h) })
		}
		spec.inspect_frame = proc(user:rawptr,_:app.Frame_Profile,nodes:[]app.Semantic_Node) {
			p := cast(^Gallery_Probe)user
			if p.pending || p.seen>=len(samples) { return }
			for node in nodes {
				if node.label != samples[p.seen].name || node.kind != .Text || node.clip.h <= 0 { continue }
				p.seen += 1
				if p.seen == len(samples) { ui.close_surface(p.host); return }
				p.pending = true
				_ = ui.schedule_surface_timer(p.host,0,proc(h:^ui.Surface,data:rawptr) {
					probe := cast(^Gallery_Probe)data
					probe.pending = false
					_ = state.send(probe.ref,demo(.Select,probe.seen))
					ui.request_redraw(h)
				},p)
				return
			}
		}
		testing.expect(t,app.run(spec))
		testing.expect_value(t,probe.seen,len(samples))
	}
}
