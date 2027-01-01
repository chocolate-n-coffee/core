#+build darwin
package main

import "core:fmt"
import "core:time"
import ui "cnc:cnc_ui"

foreign {
	cnc_overlay_position :: proc(canvas:rawptr,key:u64) -> f64 ---
}

Probe :: struct {
	host: ^ui.Surface,
	draws, builds: int,
}

main :: proc() {
	p: Probe
	ok := ui.run_surface({title="Retained overlay",width=460,height=240,user=&p,
		ready=proc(user:rawptr,h:^ui.Surface){ (cast(^Probe)user).host=h },
		frame=proc(user:rawptr,c:^ui.Canvas,r:ui.Rect) {
			probe := cast(^Probe)user
			probe.draws+=1
			ui.fill(c,r,ui.rgb(18,23,29))
			x := f32(20) if probe.draws==1 else f32(340)
			if !ui.retained_overlay(c,1,1,{x,80,80,60},1,0.4,proc(local:^ui.Canvas,box:ui.Rect,data:rawptr) {
				(cast(^Probe)data).builds+=1
				ui.fill_rounded(local,box,12,ui.rgb(42,188,150))
				ui.text(local,"CNC",22,18,16,ui.rgb(0,0,0))
			},probe) { panic("overlay rejected") }
			if probe.draws==1 {
				_ = ui.schedule_surface_timer(probe.host,100*time.Millisecond,proc(h:^ui.Surface,_:rawptr){ ui.request_redraw(h) })
				return
			}
			start := ui.ticks_ns()
			fmt.println("elapsed_ms,center_x,builds")
			for _ in 0..<12 {
				position := cnc_overlay_position(c.handle,1)
				fmt.printf("%.3f,%.3f,%d\n",f64(ui.ticks_ns()-start)/1e6,position,probe.builds)
				time.sleep(45*time.Millisecond)
			}
			ui.close_surface(probe.host)
		}})
	if !ok || p.builds!=1 || p.draws!=2 { panic("expected one build and two submissions") }
}
