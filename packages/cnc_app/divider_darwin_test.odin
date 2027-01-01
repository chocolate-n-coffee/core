#+build darwin
package cnc_app

import "core:testing"
import "core:time"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

when #config(CNC_APP_SMOKE, false) {
	@(test)
	divider_samples_latest_drag_and_release :: proc(t: ^testing.T) {
		Probe :: struct {
			host: ^ui.Surface,
			x,y: f32,
			scheduled, sampled, keyboard: bool,
			ratios: [dynamic]f32,
		}
		p: Probe
		defer delete(p.ratios)
		ok := run(Application(f32,f32,int){
			title="Divider drag", width=409, height=240, initial=0.5, user=&p,
			// Force the Metal path even for this small window.
			animate=proc(_: f32,_: Clock) -> bool { return false },
			update=proc(_: f32,value: f32) -> (f32,Maybe(int)) { return value,nil },
			view=proc(ratio: f32,c: ^Build_Context(f32)) -> Widget(f32) {
				return split_pane(c,text(c,"Left"),text(c,"Right"),ratio,proc(v:f32)->f32{return v},key=42)
			},
			on_key=proc(user:rawptr,_:^ui.Surface,_:state.Ref(f32),event:ui.Native_Event)->bool {
				if event.kind!=.Key_Down || event.key!=.Tab { return false }
				(cast(^Probe)user).keyboard=true
				return true
			},
			ready=proc(user:rawptr,h:^ui.Surface,a:^state.Actor(f32,f32,int)) {
				(cast(^Probe)user).host = h
				_ = state.subscribe(a,proc(data:rawptr,v,before,after:f32) {
					append(&(cast(^Probe)data).ratios,v)
				},user)
				_ = ui.schedule_surface_timer(h,time.Second,proc(h:^ui.Surface,_:rawptr){ ui.close_surface(h) })
			},
			inspect_frame=proc(user:rawptr,_:Frame_Profile,nodes:[]Semantic_Node) {
				p := cast(^Probe)user
				if p.scheduled { return }
				for n in nodes {
					if n.kind != .Divider { continue }
					p.scheduled = true
					ui.test_key(p.host,.Tab)
					p.x,p.y = n.bounds.x+n.bounds.w/2,n.bounds.y+n.bounds.h/2
					_ = ui.schedule_surface_timer(p.host,100*time.Millisecond,proc(h:^ui.Surface,data:rawptr) {
						p := cast(^Probe)data
						p.sampled = ui.test_divider(h,p.x,p.y)
						ui.close_surface(h)
					},user)
					break
				}
			},
		})
		testing.expect(t,ok)
		testing.expect(t,p.sampled)
		testing.expect(t,p.keyboard)
		testing.expect_value(t,len(p.ratios),4)
		if len(p.ratios)==4 {
			testing.expect_value(t,p.ratios[1],f32(0.55))
			testing.expect_value(t,p.ratios[2],f32(0.65))
			testing.expect_value(t,p.ratios[3],f32(0.40))
		}
	}
}
