package cnc_app

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import app "cnc:application"
import core "cnc:cnc_core"
import ui "cnc:cnc_ui"

@(private)
dispatch_step :: proc(session: ^app.Session($M), step: string) -> string {
	switch {
	case strings.has_prefix(step,"click="):
		label := step[6:]
		target: core.ID
		for node in app.inspect(session,context.temp_allocator) {
			if !node.actionable || node.label != label { continue }
			if target != 0 { return "ambiguous_control" }
			target = node.id
		}
		if target == 0 || !app.click(session,target) { return "control_unavailable" }
	case strings.has_prefix(step,"id="):
		id,ok := strconv.parse_u64(step[3:])
		if !ok || !app.click(session,core.ID(id)) { return "control_unavailable" }
	case strings.has_prefix(step,"type="):
		if !app.native_session(session,{kind=.Text_Input,text=step[5:]}) { return "no_editable_focus" }
	case step=="undo" || step=="redo":
		e := core.Native_Event{kind=.Key_Down,key=.Z,modifiers={.Super}}
		if step=="redo" { e.modifiers += {.Shift} }
		if !app.native_session(session,e) { return "no_editable_focus" }
	case step=="end": _ = app.input_session(session,{kind=.Key,key=.End})
	case step=="escape": _ = app.input_session(session,{kind=.Key,key=.Escape})
	case: return "unknown_step"
	}
	return ""
}

@(private)
Live :: struct {
	dir: string,
	pending: u64,
}

@(private)
live_restore :: proc(d: ^Desktop($S,$M,$C)) {
	if len(os.args)!=3 || os.args[1]!="--cnc-live" { return }
	d.live.dir = os.args[2]
	if d.app.reload_valid==nil { return }
	path := fmt.tprintf("%s/checkpoint",d.live.dir)
	data,err := os.read_entire_file(path,context.temp_allocator)
	if err!=nil { return }
	_ = os.remove(path)
	// Explicit opt-in is restricted to self-contained value snapshots.
	s: S
	if json.unmarshal(data,&s,allocator=context.temp_allocator)==nil && d.app.reload_valid(s) { d.app.initial=s }
}

@(private)
live_reply :: proc(d: ^Desktop($S,$M,$C), id: u64, err: string) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&arena)
	report := struct {
		id: u64, error: string, profile: Frame_Profile, health: Frame_Stats,
		actors, queued, observers, retained, fields: int,
		nodes: []Semantic_Node,
	}{id,err,d.session.profile,stats(&d.scheduler),len(d.runtime.entries),len(d.actor.pending),
		len(d.actor.observers),len(d.session.retained.entries),len(d.session.edits),app.inspect(&d.session,context.temp_allocator)}
	data,e := json.marshal(report)
	if e!=nil { return }
	defer delete(data)
	path := fmt.tprintf("%s/reply.tmp",d.live.dir)
	if os.write_entire_file(path,data)==nil { _ = os.rename(path,fmt.tprintf("%s/reply",d.live.dir)) }
}

@(private)
live_poll :: proc(d: ^Desktop($S,$M,$C)) {
	if d.live.dir=="" { return }
	_ = ui.schedule_surface_timer(d.host,30*time.Millisecond,proc(_: ^ui.Surface,user: rawptr) {
		live_poll(cast(^Desktop(S,M,C))user)
	},d)
	if d.session.frame_number==0 || d.live.pending!=0 { return }
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.temp_allocator = mem.dynamic_arena_allocator(&arena)
	path := fmt.tprintf("%s/request",d.live.dir)
	if !os.exists(path) { return }
	data,e := os.read_entire_file(path,context.temp_allocator)
	_ = os.remove(path)
	if e!=nil || len(data)>32768 { return }
	req: struct { id: u64, step: string }
	if json.unmarshal(data,&req,allocator=context.temp_allocator)!=nil || req.id==0 { return }
	err := ""
	switch req.step {
	case "inspect":
	case "checkpoint":
		if d.app.reload_valid!=nil && d.app.reload_valid(d.actor.snapshot) {
			bytes,failed := json.marshal(d.actor.snapshot)
			defer delete(bytes)
			if failed!=nil || os.write_entire_file(fmt.tprintf("%s/checkpoint",d.live.dir),bytes)!=nil {
				err="checkpoint_failed"
			}
		}
	case:
		err = dispatch_step(&d.session,req.step)
		if err=="" {
			d.live.pending=req.id
			ui.request_redraw(d.host)
			return
		}
	}
	live_reply(d,req.id,err)
}
