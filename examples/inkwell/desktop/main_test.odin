package main

import "core:testing"
import "core:encoding/json"
import "core:os"
import "core:strings"
import app "cnc:cnc_app"
import runtime_ui "cnc:application"

@(test)
protect_edits :: proc(t:^testing.T) {
	s:=Model{connected=true,dirty=true}
	for kind in ([2]string{"get","logout"}) {
		next,cmd:=update(s,{kind=kind})
		testing.expect(t,cmd==nil && next.dirty)
		delete(next.message)
	}
	cmd:Maybe(Request)
	s,cmd=update(s,{kind="new"})
	testing.expect(t,cmd==nil && s.modal=="discard")
	s,cmd=update(s,{kind="publish"})
	testing.expect(t,cmd==nil)
}

@(test)
publish_requires_confirmation :: proc(t:^testing.T) {
	s:=Model{connected=true,id="abc",rev="123"}
	_,cmd:=update(s,{kind="publish"})
	testing.expect(t,cmd==nil)
	s,_=update(s,{kind="confirm"})
	s,cmd=update(s,{kind="publish"})
	testing.expect(t,s.pending=="publish" && cmd.?.rev=="123")
	_,cmd=update(s,{kind="save"})
	testing.expect(t,cmd==nil)
}

when #config(INKWELL_FIXTURE,false) {
	// Only run against a disposable local dev instance.
	@(test)
	draft_round_trip :: proc(t:^testing.T) {
		url,_:=os.lookup_env("INKWELL_URL",context.temp_allocator)
		if !testing.expect(t,url=="http://127.0.0.1:4439"){return}
		s:=Model{}
		defer {
			clear_posts(&s)
			load_doc(&s,{})
			delete(s.message)
			free_all(context.temp_allocator)
		}
		for e in ([7]Event{{kind="local"},{kind="title",value="Designing for a quieter desktop"},
			{kind="body",value="Good tools leave room for thought."},{kind="save"},
			{kind="body",value="A second draft."},{kind="save"},{kind="list"}}) {
			cmd:Maybe(Request)
			s,cmd=update(s,e)
			if cmd==nil {continue}
			payload,_:=json.marshal(cmd.?)
			reply:=execute(payload).?
			delete(payload)
			s,_=update(s,reply)
			delete(reply.response)
			if !testing.expectf(t,s.connected && (s.message=="" || s.message=="Draft saved"),"%s",s.message){return}
		}
		testing.expect(t,s.id!="" && s.rev!="" && s.status=="draft" && !s.dirty && len(s.posts)>=2)
		testing.expect(t,strings.trim_space(s.body)=="A second draft.")
		session:Session
		spec:=specification(&session)
		spec.initial=s
		testing.expect(t,app.preview(spec,{"screenshot"}))
	}
}

@(test)
sidebar_dependencies :: proc(t: ^testing.T) {
	// An empty viewport exercises construction without a window or font backend.
	session: runtime_ui.Session(Event)
	runtime_ui.init_session(&session, {}, {}, {clear_clip = proc(_: ^runtime_ui.Canvas) {}}, {})
	defer runtime_ui.destroy_session(&session)
	s := Model{connected=true}
	defer {
		clear_posts(&s)
		load_doc(&s,{})
		delete(s.query)
		delete(s.message)
	}
	runtime_ui.draw_session(&session, s, view, {}, {})
	testing.expect_value(t, session.profile.retained_misses, 1)
	for e in ([4]Event{{kind="title",value="Draft"}, {kind="body",value="Text"},
		{kind="query",value="post"}, {kind="filter",index=1}}) {
		s,_ = update(s,e)
		runtime_ui.draw_session(&session, s, view, {}, {})
		edit := e.kind=="title" || e.kind=="body"
		testing.expect_value(t, session.profile.retained_hits, int(edit))
		testing.expect_value(t, session.profile.retained_misses, int(!edit))
	}
	s.pending = "list"
	s,_ = update(s,{kind="reply",response=transmute([]byte)string(`{"posts":[{"title":"My post","status":"draft","id":"a"}]}`)})
	runtime_ui.draw_session(&session, s, view, {}, {})
	testing.expect(t, len(s.posts)==1 && session.profile.retained_misses==1)
	load_doc(&s,{id="a"})
	runtime_ui.draw_session(&session, s, view, {}, {})
	testing.expect_value(t, session.profile.retained_misses, 1)
}
