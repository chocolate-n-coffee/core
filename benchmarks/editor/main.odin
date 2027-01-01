package main

import "core:fmt"
import "core:os"
import "core:time"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

N :: 240
Model :: struct { value: [512]byte, length: int }
Event :: distinct string
Ctx :: app.Build_Context(Event)
Widget :: app.Widget(Event)
Probe :: struct {
	host: ^ui.Surface,
	heights: core.Sum_Tree,
	start: u64,
	sent, received, layout, paint, rows: int,
	frame, latency: [N]u64,
}
probe: Probe

main :: proc() {
	probe.heights = core.make_sum_tree(1_000_000,32)
	defer core.destroy_sum_tree(&probe.heights)
	ok := app.run(app.Application(Model,Event,int){
		title="CNC editor benchmark",width=1080,height=720,mode=.Light,
		update=proc(before:Model, e:Event) -> (Model,Maybe(int)) {
			s := before
			s.length = copy(s.value[:],transmute([]byte)e)
			probe.received=s.length
			return s,nil
		},
		view=proc(s:Model,c:^Ctx)->Widget {
			list := app.indexed_list(c,&probe.heights,0,proc(c:^Ctx,i:int,_:rawptr)->Widget{
				return app.column(c,{app.text(c,fmt.aprintf("Post %d",i,allocator=c.allocator))})
			})
			buffer := s.value
			editor := app.textarea(c,string(buffer[:s.length]),proc(v:string)->Event{return Event(v)},"Editor")
			return app.row(c,{app.sized(list,core.fixed(230),core.grow()),app.expanded(editor)},align=.Stretch)
		},
		ready=proc(_:rawptr,host:^ui.Surface,_:^state.Actor(Model,Event,int)){
			probe.host=host
			_ = ui.schedule_surface_timer(host,100*time.Millisecond,proc(h:^ui.Surface,_:rawptr){
				_ = h.app.input(h.app.user,{kind=.Key,key=.Tab})
				ui.request_redraw(h)
			})
			_ = ui.schedule_surface_timer(host,20*time.Second,proc(h:^ui.Surface,_:rawptr){ui.close_surface(h)})
		},
		inspect_frame=proc(_:rawptr,p:app.Frame_Profile,nodes:[]app.Semantic_Node){
			if probe.sent!=probe.received { return }
			focused:=false
			for n in nodes { if n.label=="Editor" && n.focused { focused=true } }
			if !focused { return }
			if probe.sent>0 {
				i:=probe.sent-1
				probe.frame[i]=u64(p.layout_ns+p.paint_ns)
				probe.latency[i]=ui.ticks_ns()-probe.start
				probe.layout+=p.layout_reused
				probe.paint+=p.paint_reused
				probe.rows+=p.rows_reused
			}
			if probe.sent==N { ui.close_surface(probe.host); return }
			// Enqueue on the next UI pass, outside the current frame callback.
			probe.sent+=1
			probe.start=ui.ticks_ns()
			_ = ui.schedule_surface_timer(probe.host,0,proc(h:^ui.Surface,_:rawptr){
				_ = h.app.native(h.app.user,h,{kind=.Text_Input,window=h.id,text="a",timestamp_ns=ui.ticks_ns()})
				ui.request_redraw(h)
			})
		},
	})
	if !ok || probe.received!=N { fmt.eprintln("Incomplete",probe.received); os.exit(1) }
	fmt.println("sample,layout_paint_ns,enqueue_to_inspect_ns")
	for i in 0..<N { fmt.printf("%d,%d,%d\n",i+1,probe.frame[i],probe.latency[i]) }
	fmt.eprintln("Reused layout / paint / rows",probe.layout,probe.paint,probe.rows)
}
