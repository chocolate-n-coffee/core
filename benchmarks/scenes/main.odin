#+build darwin
// Native Metal stress traces. Times cover command production and callback
// cadence separately. These are renderer workloads, not widget benchmarks.
package main

import "core:fmt"
import "core:os"
import "core:slice"
import ui "cnc:cnc_ui"

N :: 60
WARM :: 10
Scene :: struct {
	host: ^ui.Surface,
	mode: string,
	step, snapshots, warm_snapshots: int,
	last: u64,
	times, build: [N]u64,
	values: [20000]int,
	strings: [1000]string,
	messages: [10000]string,
	pos, speed: [200]f32,
}

draw :: proc(user: rawptr, c: ^ui.Canvas, viewport: ui.Rect) {
	s := cast(^Scene)user
	start := ui.ticks_ns()
	if !c.metal {
		if s.step<WARM { s.warm_snapshots+=1 } else { s.snapshots+=1 }
	}
	ui.fill(c,viewport,ui.rgb(12,16,24))
	ink := ui.rgb(240,242,255)
	blue := ui.rgb(80,138,225)
	switch s.mode {
	case "dash5", "dash20":
		cols := 100 if s.mode == "dash5" else 200
		w,h := viewport.w/f32(cols),viewport.h/f32(cols/2)
		for i in 0..<cols*cols/2 {
			if i%5==s.step%5 { s.values[i]=(s.values[i]*31+7)%1000 }
			k := s.values[i]
			x,y := w*f32(i%cols),h*f32(i/cols)
			ui.fill_rounded(c,{x,y,w-0.5,h-0.5},1,ui.rgb(22+u8(k/8),32+u8(k/12),44))
			ui.text(c,s.strings[k],x,y,w*0.49,ink,w)
		}
	case "chat":
		for i in 0..<22 {
			y := f32(i)*32
			ui.fill_rounded(c,{12,y,760,30},6,ui.rgb(30,37,60))
			line := s.messages[9978+i]
			if i==21 { line = line[:1+s.step%len(line)] }
			ui.text(c,line,20,y+4,16,ink)
		}
	case "graph":
		for i in 0..<5000 {
			x := f32(i%100)*10+f32(s.step)
			y := f32(i/100)*14+4
			if i%100!=99 { ui.fill(c,{x,y+2,10,1},ink) }
			ui.fill_rounded(c,{x,y,6,6},3,blue)
		}
	case "springs":
		for &v,i in s.pos {
			goal := f32((s.step/20+i)%2)*32
			s.speed[i] += (goal-v)*0.09-s.speed[i]*0.25
			v += s.speed[i]
			ui.fill_rounded(c,{f32(i%20)*54,f32(i/20)*72+v,30,30},6,blue)
		}
	}
	if s.step>=WARM {
		s.times[s.step-WARM]=start-s.last
		s.build[s.step-WARM]=ui.ticks_ns()-start
	}
	s.last=start
	s.step+=1
	if s.step==N+WARM { ui.close_surface(s.host) } else { ui.request_redraw(s.host) }
}

main :: proc() {
	if len(os.args)!=2 { os.exit(2) }
	s := new(Scene)
	defer free(s)
	s.mode=os.args[1]
	switch s.mode {
	case "dash5", "dash20", "chat", "graph", "springs":
	case: os.exit(2)
	}
	for &v,i in s.values { v=i*7919%1000 }
	for &v,i in s.strings { v=fmt.aprintf("%d",i) }
	defer for v in s.strings { delete(v) }
	if s.mode=="chat" {
		for &v,i in s.messages { v=fmt.aprintf("Message %d   The latest change is ready to review in the desktop workspace.",i) }
	}
	defer for v in s.messages { if len(v)>0 { delete(v) } }
	if !ui.run_surface({title="CNC scenes",width=1080,height=720,animated=true,frame=draw,user=s,
		ready=proc(data:rawptr,h:^ui.Surface){ (cast(^Scene)data).host=h }}) || s.step!=N+WARM { os.exit(1) }
	slice.sort(s.times[:])
	slice.sort(s.build[:])
	fmt.printf("%s,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%d\n",s.mode,N,
		f64(s.times[29]+s.times[30])/2e6,f64(s.times[56])/1e6,f64(s.times[59])/1e6,
		f64(s.build[29]+s.build[30])/2e6,f64(s.build[56])/1e6,s.snapshots,s.warm_snapshots)
}
