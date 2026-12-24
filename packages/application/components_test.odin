#+build !js
package application

import "core:mem"
import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"
import state "cnc:cnc_state"

@(test)
component_layout_and_overlay_edges :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	offsets: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	canvas := test_canvas()
	viewport := core.Rect{0,0,640,480}
	ctx, f := test_context(int,&arena,&canvas,&offsets,&edits,viewport)
	child := button(&ctx,"Action",1)
	frame := sized(aspect_ratio(&ctx,2,child),core.fixed(200))
	build_frame(&f,&ctx,column(&ctx,{frame}),{})
	testing.expect_value(t,f.controls[0].bounds,core.Rect{0,0,200,100})
	options := [2]Widget(int){child,button(&ctx,"Other",2)}
	rtl := direction(&ctx,options[:],.RTL)
	testing.expect_value(t,rtl.children[0].label,"Other")
	testing.expect_value(t,options[0].label,"Action")
	for edge in ([3]Placement{.Left,.Right,.Bottom}) {
		ctx,f = test_context(int,&arena,&canvas,&offsets,&edits,viewport)
		w := overlay(&ctx,child,card(&ctx,{button(&ctx,"Close",2)}),edge,true,true,2)
		build_frame(&f,&ctx,w,{})
		r := f.modal_bounds
		testing.expect(t,f.modal && f.modal_shade && len(f.controls)==1 && f.controls[0].label=="Close")
		if edge == .Bottom { testing.expect(t,r.y+r.h==480 && r.w==640) }
		else { testing.expect(t,r.h==480 && r.x==(340 if edge==.Right else 0)) }
	}
}

@(test)
otp_insert_obeys_selection_and_length :: proc(t: ^testing.T) {
	field: Field_State
	defer core.text_edit_destroy(&field.edit)
	testing.expect(t,core.text_edit_init(&field.edit,"1234")==nil)
	node := View_Node(int){edit=&field,widget={digit_limit=4}}
	core.text_edit_set_selection(&field.edit,1,3)
	testing.expect(t,!insert_field(&node,"abc"))
	testing.expect(t,insert_field(&node,"x9-87"))
	testing.expect_value(t,core.text_edit_text(&field.edit),"1984")
	testing.expect(t,!insert_field(&node,"0"))
}

@(test)
table_query_preserves_source_and_ties :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	ctx := Build_Context(int){allocator=mem.dynamic_arena_allocator(&arena),theme=theme.LIGHT}
	rows := [4]Table_Row{{{"b","Ready"},1},{{"a","ready"},2},{{"a","Ready"},3},{{"c","Draft"},4}}
	page,total := query_rows(&ctx,rows[:],{filter="READY",sort=true,page_size=2})
	testing.expect(t,total==3 && len(page)==2 && page[0].key==2 && page[1].key==3)
	page,total = query_rows(&ctx,rows[:],{sort=true,descending=true,page_size=3,page=max(int)})
	testing.expect(t,total==4 && len(page)==1 && page[0].key==3)
	testing.expect(t,rows[0].key==1 && rows[3].key==4)
	page,total = query_rows(&ctx,rows[:],{filter="absent",page_size=1})
	testing.expect(t,len(page)==0 && total==0)
}

@(test)
message_scroller_follows_only_when_requested :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	offsets: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	canvas := test_canvas()
	for follow in ([2]bool{false,true}) {
		ctx, f := test_context(int,&arena,&canvas,&offsets,&edits,{0,0,200,80})
		panel := message_scroller(&ctx,{skeleton(&ctx,120,200)},follow)
		build_frame(&f,&ctx,panel,{})
		testing.expect_value(t,f.nodes[0].layout.offset,f32(120 if follow else 0))
	}
}

@(test)
tab_drag_reorders_only_within_one_bar :: proc(t: ^testing.T) {
	rt: state.Runtime
	defer state.shutdown(&rt)
	actor: state.Actor(int,int,int)
	ref := state.start(&rt,&actor,0,{transition=proc(_,msg:int)->(int,Maybe(int)){return msg,nil}})
	session: Session(int)
	init_session(&session,ref,{},test_canvas(),{})
	defer destroy_session(&session)
	ctx, frame := test_context(int,&session.arena,&session.canvas,&session.scroll,&session.edits,{0,0,480,200})
	bar := tab_bar(&ctx,{{label="One",message=10},{label="Two",message=20}},2,proc(a,b:int)->int{return a*10+b})
	build_frame(&frame,&ctx,column(&ctx,{bar,button(&ctx,"Outside",30)}),{})
	session.frame = frame
	a,b,outside := frame.controls[0].bounds,frame.controls[1].bounds,frame.controls[2].bounds
	for target,i in ([2]core.Rect{outside,b}) {
		_ = input_session(&session,{kind=.Down,x=a.x+1,y=a.y+1})
		_ = input_session(&session,{kind=.Up,x=target.x+1,y=target.y+1})
		testing.expect_value(t,actor.snapshot,i)
	}
}

@(test)
hover_card_reveals_content_on_focus :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	offsets: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	canvas := test_canvas()
	ctx,f := test_context(int,&arena,&canvas,&offsets,&edits,{0,0,320,200})
	w := hover_card(&ctx,button(&ctx,"Profile",1),text(&ctx,"Details"))
	build_frame(&f,&ctx,w,{})
	testing.expect_value(t,len(f.nodes),2)
	id := f.controls[0].id
	ctx,f = test_context(int,&arena,&canvas,&offsets,&edits,{0,0,320,200})
	build_frame(&f,&ctx,w,{interaction={focused=id}})
	testing.expect_value(t,len(f.nodes),3)
	testing.expect(t,!f.modal && f.nodes[2].widget.label=="Details")
}
