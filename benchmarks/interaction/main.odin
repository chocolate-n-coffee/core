package main

import "core:fmt"
import "core:os"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

N :: 240
Model :: struct { bytes: [N]byte, count: int }
Ctx :: app.Build_Context(u8)
Widget :: app.Widget(u8)
Run :: struct {
	host: ^ui.Surface,
	typing, pending: bool,
	step, first_row, rendered: int,
	times: [N+1]u64,
}
run: Run

advance :: proc(h: ^ui.Surface, _: rawptr) {
	n := run.step
	run.times[n] = ui.ticks_ns()
	if run.typing {
		if run.rendered != n { panic("missing character") }
	} else if run.first_row != n*2 { panic("wrong scroll offset") }
	if n == N { ui.close_surface(h); return }
	run.step += 1
	run.pending = false
	if run.typing {
		_ = h.app.native(h.app.user,h,{kind=.Key_Down,window=h.id,keycode='a'})
	} else {
		_ = h.app.input(h.app.user,{kind=.Wheel,x=320,y=240,wheel=64})
	}
	ui.request_redraw(h)
}

view :: proc(model: Model, ctx: ^Ctx) -> Widget {
	if !run.pending {
		run.pending = true
		_ = ui.schedule_surface_timer(run.host,0,advance)
	}
	if run.typing {
		run.rendered = model.count
		lines: [N/24]Widget
		bytes := model.bytes
		for i in 0..<(model.count+23)/24 {
			value := string(bytes[i*24:min(model.count,(i+1)*24)])
			lines[i] = app.sized(app.text(ctx,value,size=16),core.grow(),core.fixed(32))
		}
		return app.column(ctx,lines[:(model.count+23)/24],align=.Stretch)
	}
	run.first_row = -1
	return app.tiled_list(ctx,1_000_000,32,proc(ctx: ^Ctx,i: int,_: rawptr)->Widget {
		return app.text(ctx,fmt.aprintf("Record %07d",i+1,allocator=ctx.allocator),size=16)
	},proc(_:int,_:int,_:rawptr) -> u64 { return 0 },key=42)
}

main :: proc() {
	if len(os.args)!=2 || (os.args[1]!="scroll" && os.args[1]!="typing") { os.exit(2) }
	run.typing = os.args[1]=="typing"
	ok := app.run(app.Application(Model,u8,int){
		title="Interaction",width=1080,height=720,mode=.Light,view=view,
		inspect_frame=proc(_:rawptr,_:app.Frame_Profile,nodes:[]app.Semantic_Node) {
			if run.typing { return }
			for node in nodes {
				if node.kind != .Text || len(node.label)!=14 { continue }
				row := 0
				for digit in node.label[7:] { row = 10*row+int(digit)-48 }
				run.first_row = row-1
				break
			}
		},
		ready=proc(_:rawptr,h:^ui.Surface,_:^state.Actor(Model,u8,int)){ run.host=h },
		native=proc(_:rawptr,_:^ui.Surface,ref:state.Ref(u8),event:ui.Native_Event)->bool {
			if event.kind==.Key_Down && event.keycode=='a' { return state.send(ref,u8('a')) }
			return false
		},
		update=proc(before:Model,key:u8)->(Model,Maybe(int)){
			s := before
			s.bytes[s.count]=key
			s.count+=1
			return s,nil
		},
	})
	if !ok || run.times[N]==0 { os.exit(1) }
	for i in 1..=N { fmt.printf("%d,%d\n",i,run.times[i]-run.times[i-1]) }
}
