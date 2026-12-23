package main

import "core:encoding/json"
import "core:time"
import "core:io"
import "core:mem"
import "core:os"
import "core:strings"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"
import theme "cnc:cnc_theme"

Post :: struct { id, title, status: string }
Reply :: struct { error, note, id, rev, title, body, status: string, posts: []Post }
Request :: struct { action, id, rev, title, body: string, dev: bool }
Model :: struct {
	connected, dev, dirty, reading: bool,
	id, rev, title, body, query, status, message, pending, modal: string,
	posts: []Post,
	filter, generation: int,
	posts_revision, query_revision, filter_revision: u64,
}
Event :: struct { kind, value: string, index: int, response: []byte }
Ctx :: app.Build_Context(Event)
Widget :: app.Widget(Event)

replace :: proc(dest: ^string, value: string) {
	owned := strings.clone(value)
	delete(dest^)
	dest^ = owned
}

clear_posts :: proc(s: ^Model) {
	s.posts_revision += 1
	for p in s.posts { delete(p.title); delete(p.id); delete(p.status) }
	delete(s.posts)
	s.posts = nil
}

load_doc :: proc(s: ^Model, r: Reply) {
	replace(&s.title,r.title)
	replace(&s.body,r.body)
	replace(&s.id,r.id)
	replace(&s.rev,r.rev)
	replace(&s.status,r.status)
	s.dirty, s.reading = false,false
	s.generation += 1
}

update :: proc(before: Model, e: Event) -> (Model, Maybe(Request)) {
	s := before
	if s.pending != "" && e.kind != "reply" { return s,nil }
	action := e.kind
	switch action {
	case "title": replace(&s.title,e.value); s.dirty = true
	case "body": replace(&s.body,e.value); s.dirty = true
	case "query":
		if s.query != e.value {
			replace(&s.query,e.value)
			s.query_revision += 1
		}
	case "filter":
		if s.filter != e.index { s.filter = e.index; s.filter_revision += 1 }
	case "preview": s.reading = !s.reading
	case "cancel": s.modal = ""
	case "connect","confirm","discard","close": s.modal = action
	case "new":
		if s.dirty { s.modal = "discard" } else { load_doc(&s,{}) }
	case "reset": s.modal = ""; load_doc(&s,{})
	case "reply":
		op := s.pending
		s.pending = ""
		arena: mem.Dynamic_Arena
		mem.dynamic_arena_init(&arena)
		defer mem.dynamic_arena_destroy(&arena)
		r: Reply
		if len(e.response)==0 || json.unmarshal(e.response,&r,allocator=mem.dynamic_arena_allocator(&arena)) != nil {
			replace(&s.message,"Cannot reach the EmDash helper.")
			return s,nil
		}
		if r.error!="" { replace(&s.message,r.error); return s,nil }
		replace(&s.message,r.note)
		if op=="admin" || op=="blog" { return s,nil }
		s.modal = ""
		if op=="logout" {
			clear_posts(&s)
			load_doc(&s,{})
			replace(&s.query,"")
			s.connected,s.dev = false,false
			return s,nil
		}
		s.connected = true
		if op=="get" || op=="save" { load_doc(&s,r) }
		if op=="publish" { replace(&s.status,"published"); replace(&s.rev,r.rev) }
		if op!="get" && r.posts!=nil {
			clear_posts(&s)
			s.posts = make([]Post,len(r.posts))
			for p,i in r.posts { s.posts[i] = {strings.clone(p.id),strings.clone(p.title),strings.clone(p.status)} }
		}
		return s,nil
	case:
		if s.dirty && (action=="get" || action=="logout") {
			replace(&s.message,"Save or discard your edits first.")
			return s,nil
		}
		if action=="quit" && s.modal!="close" {return s,nil}
		if action=="save" && !s.connected { s.modal="connect"; return s,nil }
		if action=="save" && s.id!="" && s.rev=="" {replace(&s.message,"Reopen this post before editing."); return s,nil}
		if action=="save" && !s.dirty && s.id!="" { return s,nil }
		if action=="save" && strings.trim_space(s.title)=="" { replace(&s.message,"Add a title before saving."); return s,nil }
		if action=="local" { s.dev=true; action="list" }
		if action=="login" || action=="resume" { s.dev=false }
		if action=="publish" && (s.dirty || s.id=="" || s.modal!="confirm") { return s,nil }
		if action=="publish" { s.modal="" }
		req := Request{action=action,dev=s.dev}
		if action=="get" { req.id=s.posts[e.index].id }
		if action=="publish" || action=="save" { req.id,req.rev=s.id,s.rev }
		if action=="save" { req.title,req.body=s.title,s.body }
		s.pending=action
		replace(&s.message,"")
		return s,req
	}
	if action=="title" || action=="body" || action=="reset" { replace(&s.message,"") }
	return s,nil
}

// The serialized request crosses the worker boundary. Never place draft text
// or credentials in command-line arguments.
execute :: proc(input: []byte) -> Maybe(Event) {
	f,err := os.create_temp_file("","inkwell-*")
	if err!=nil { return Event{kind="reply"} }
	defer os.close(f)
	if os.remove(os.name(f))!=nil { return Event{kind="reply"} }
	if _,write_err:=io.write_full(os.to_writer(f),input); write_err!=nil { return Event{kind="reply"} }
	if _,seek_err:=os.seek(f,0,.Start); seek_err!=nil { return Event{kind="reply"} }
	result,out,errors,problem:=os.process_exec({command={"node","../desktop/bridge.mjs"},working_dir="examples/inkwell/web",stdin=f},context.allocator)
	delete(errors)
	if problem!=nil || result.exit_code!=0 { delete(out); return Event{kind="reply"} }
	return Event{kind="reply",response=out}
}

effect :: proc(_: rawptr,host: ^ui.Surface,ref: state.Ref(Event),req: Request) {
	if req.action=="quit" { ui.close_surface(host); return }
	data,err:=json.marshal(req)
	if err!=nil || !app.worker(host,ref,data,execute,proc(input: []byte,result: Maybe(Event)){
		delete(input)
		if msg,ok:=result.?; ok { delete(msg.response) }
	}) {
		delete(data)
		_ = state.send(ref,Event{kind="reply"})
	}
}

Session :: struct { actor: ^state.Actor(Model,Event,Request), smoke: bool, passed: bool }

ready :: proc(user:rawptr,host:^ui.Surface,actor:^state.Actor(Model,Event,Request)){
	session:=cast(^Session)user
	session.actor=actor
	if !session.smoke { return }
	_ = state.subscribe(actor,proc(user:rawptr,e:Event,_:Model,after:Model){
		if e.kind=="reply" && after.connected && len(after.posts)>0 { (cast(^Session)user).passed=true }
	},user)
	_ = state.send(actor.ref,Event{kind="local"})
	_ = ui.schedule_surface_timer(host,3*time.Second,proc(host:^ui.Surface,_:rawptr){ui.close_surface(host)})
}

native :: proc(user:rawptr,host:^ui.Surface,ref:state.Ref(Event),event:ui.Native_Event)->bool{
	if event.kind!=.Close_Requested {return false}
	s:=(cast(^Session)user).actor.snapshot
	if s.pending!="" {return true}
	if !s.dirty {return false}
	return state.send(ref,Event{kind="close"})
}

shortcuts := [?]app.Command(Event){{title="Save draft",keycode='s',modifiers={.Super},message={kind="save"}},
			{title="New post",keycode='n',modifiers={.Super},message={kind="new"}}}

specification :: proc(session:^Session)->app.Application(Model,Event,Request){
	light:=theme.LIGHT
	light.colors.canvas={255,255,255,255}
	light.colors.sidebar={246,246,245,255}
	light.colors.ink={35,35,34,255}
	light.colors.accent={34,34,33,255}
	light.colors.on_accent={255,255,255,255}
	light.colors.hover={232,232,230,255}
	light.colors.border={228,228,225,255}
	light.radius.sm,light.radius.md=7,9
	return {
		user=session,ready=ready,native=native,
		title="Inkwell",width=1120,height=760,minimum={900,580},window_name="Inkwell",
		transparent_titlebar=true,accessibility=true,mode=.System,light=light,
		update=update,view=view,effect=effect,
		commands=shortcuts[:],
	}
}

main :: proc(){
	session:=Session{smoke=len(os.args)==2 && os.args[1]=="--smoke"}
	if !app.run(specification(&session)) || (session.smoke && !session.passed) {os.exit(1)}
}
