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
