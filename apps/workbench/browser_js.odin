package main

import "base:runtime"
import app "cnc:application"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"

import browser "cnc:platform/web"

hybrid: bool
rt: state.Runtime
actor: state.Actor(Snapshot,Message,int)
session: app.Session(Message)
main :: proc() {
	ref := state.start(&rt,&actor,Snapshot{},{
		transition=update,
		execute=proc(_: rawptr,_: state.Ref(Message),command: int) { browser.effect(command) },
	})
	app.init_session(&session,ref,.Full_Bars,browser.canvas(),browser.services())
}

@(export)
sample_count :: proc "c" () -> int { return len(samples) }

@(export)
control :: proc "c" (action,index: int) {
	context = runtime.default_context()
	switch action {
	case 0:
		if index<0 || index>=len(samples) { return }
		_ = state.send(actor.ref,demo(.Select,index))
	case 1: _ = state.send(actor.ref,demo(.Theme))
	case 2: _ = state.send(actor.ref,demo(.Reset))
	case 3: _ = state.send(actor.ref,demo(.Disable))
	case 4: _ = state.send(actor.ref,demo(.Variant,clamp(index,0,1)))
	case 5: _ = state.send(actor.ref,demo(.Choose,clamp(index,0,1)))
	case 7: hybrid = index != 0
	case 6: _ = state.send(actor.ref,{action=.Gallery,demo=.Result,query=browser.input_text(index)})
	}
}

browser_view :: proc(s: Snapshot,ctx: ^Context) -> Widget {
	child := sample_view(ctx,s)
	child.disabled ||= s.gallery.disabled
	child.key = core.ID(1000+s.gallery.index)
	root := app.card(ctx,{child})
	root.box.align = .Center
	root.box.justify = .Center
	if child.box.width.kind == .Grow || samples[s.gallery.index].height>0 { root.box.align = .Stretch }
	return root
}

@(export)
draw :: proc "c" (w,h,scale: f32,ms: u32) -> bool {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	session.clock.now_ms = u64(ms)
	session.canvas.scale = scale
	s := actor.snapshot
	app.draw_session(&session,s,browser_view,theme.DARK if s.gallery.dark else theme.LIGHT,{0,0,w,h},
		browser.presenter(Message) if hybrid else nil)
	return session.frame.refresh || (ms!=0 && samples[s.gallery.index].name=="Spinner")
}

@(export)
dispatch :: proc "c" (kind: int,x,y,dy: f32,key,mods,n: int) -> bool {
	context = runtime.default_context()
	return browser.dispatch(&session,kind,x,y,dy,key,mods,n)
}

@(export)
action :: proc "c" (id: u64,n: int,value: f32) -> bool {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	return browser.action(&session,core.ID(id),n,value)
}
