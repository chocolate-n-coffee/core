#+build js
package cnc_app

import "base:runtime"
import app "cnc:application"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"
import browser "cnc:platform/web"

// The web host substitutes only the entry point. Constructors come from
// cnc_app/widgets.odin and each WASM instance owns one actor and session.
Application :: struct($S, $M, $C: typeid) {
	title: cstring,
	width, height: i32,
	mode: theme.Mode,
	preset: core.Preset,
	initial: S,
	// Optional web hash routing. Decode must not retain the borrowed URL.
	route: proc(string) -> (M, bool),
	location: proc(S) -> string,
	replace_history: proc(M) -> bool,
	update: proc(S, M) -> (S, Maybe(C)),
	view: proc(S, ^Build_Context(M)) -> Widget(M),
	reload_valid: proc(S) -> bool,
	animate: proc(S, Clock) -> bool,
}

Host :: struct($S, $M, $C: typeid) {
	spec: Application(S,M,C),
	rt: state.Runtime,
	actor: state.Actor(S,M,C),
	session: app.Session(M),
}

foreign import bridge "cnc"
@(default_calling_convention="c")
foreign bridge {
	configure :: proc(title: cstring, dark: bool) ---
	write_location :: proc(data: [^]u8, size: int, replace: bool) ---
	system_dark :: proc() -> bool ---
	reduced_motion :: proc() -> bool ---
}

read_location: proc(string)
restoring: bool

@(export)
routing_enabled :: proc "c" () -> bool {
	return read_location != nil
}

@(export)
navigate :: proc "c" (n: int) {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	if owner == nil || read_location == nil || n < 0 || n > len(browser.buffer) { return }
	restoring = true
	defer restoring = false
	read_location(string(browser.buffer[:n]))
}

owner: rawptr
release: proc()
paint: proc(f32,f32,f32,u32) -> bool
activate: proc(core.ID,int,f32) -> bool
event: proc(int,f32,f32,f32,int,int,int) -> bool

run :: proc(spec: Application($S,$M,$C)) -> bool {
	h := new(Host(S,M,C))
	owner = h
	release = proc() {
		host := cast(^Host(S,M,C))owner
		app.destroy_session(&host.session)
		state.shutdown(&host.rt)
		free(host)
		owner = nil
	}
	h.spec = spec
	configure(spec.title,spec.mode == .Dark || (spec.mode == .System && system_dark()))
	ref := state.start(&h.rt,&h.actor,spec.initial,{transition=spec.update})
	if spec.route != nil && spec.location != nil {
		read_location = proc(url: string) {
			host := cast(^Host(S,M,C))owner
			if msg, ok := host.spec.route(url); ok { state.send(host.actor.ref, msg) }
			path := host.spec.location(host.actor.snapshot)
			write_location(raw_data(path), len(path), true)
		}
		state.subscribe(&h.actor, proc(user: rawptr, msg: M, before, after: S) {
			if restoring { return }
			spec := &(cast(^Host(S,M,C))user).spec
			path := spec.location(after)
			if path != spec.location(before) {
				write_location(raw_data(path), len(path), spec.replace_history != nil && spec.replace_history(msg))
			}
		}, h)
	}
	app.init_session(&h.session,ref,spec.preset,browser.canvas(),browser.services())
	paint = proc(w,h,scale: f32,ms: u32) -> bool {
		host := cast(^Host(S,M,C))owner
		host.session.clock.now_ms = u64(ms)
		host.session.canvas.scale = scale
		dark := host.spec.mode == .Dark || (host.spec.mode == .System && system_dark())
		configure(host.spec.title,dark)
		host.session.clock.reduced_motion = reduced_motion()
		tokens := theme.DARK if dark else theme.LIGHT
		app.draw_session(&host.session,host.actor.snapshot,host.spec.view,tokens,{0,0,w,h}, browser.presenter(M))
		return host.session.frame.refresh || (!host.session.clock.reduced_motion && host.spec.animate != nil && host.spec.animate(host.actor.snapshot,host.session.clock))
	}
	activate = proc(id: core.ID,n: int,value: f32) -> bool {
		host := cast(^Host(S,M,C))owner
		return browser.action(&host.session,id,n,value)
	}
	event = proc(kind: int,x,y,dy: f32,key,mods,n: int) -> bool {
		host := cast(^Host(S,M,C))owner
		return browser.dispatch(&host.session,kind,x,y,dy,key,mods,n)
	}
	return true
}

@(export)
draw :: proc "c" (w,h,scale: f32,ms: u32) -> bool {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	return paint(w,h,scale,ms)
}

@(export)
action :: proc "c" (id: u64,n: int,value: f32) -> bool {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	return activate(core.ID(id),n,value)
}

@(export)
dispatch :: proc "c" (kind: int,x,y,dy: f32,key,mods,n: int) -> bool {
	context = runtime.default_context()
	defer free_all(context.temp_allocator)
	return event(kind,x,y,dy,key,mods,n)
}

@(export)
dispose :: proc "c" () {
	context = runtime.default_context()
	if owner != nil { release() }
}
