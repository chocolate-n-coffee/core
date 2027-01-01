#+build !js
package application

import "core:testing"
import "core:math"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
no_paint :: proc(_:Surface_Node(int))->bool { return false }

@(test)
retarget_reversal_settlement_and_motion_change :: proc(t:^testing.T) {
	a,b:Transition
	_ = retarget(&a,{},0,100,.Linear)
	_ = retarget(&b,{},10,100)
	_ = retarget(&a,{},100,100,.Linear)
	testing.expect_value(t,retarget(&a,{25,false},100,100,.Linear),f32(25))
	testing.expect_value(t,a.start,u64(0))
	testing.expect_value(t,retarget(&a,{50,false},0,100,.Linear),f32(50))
	testing.expect_value(t,retarget(&a,{100,false},0,100,.Linear),f32(25))
	testing.expect(t,a.running && !b.running && b.value==10)
	testing.expect_value(t,retarget(&a,{150,false},0,100),f32(0))
	testing.expect(t,!a.running)
	_ = retarget(&a,{180,false},70,100)
	testing.expect_value(t,retarget(&a,{185,true},70,100),f32(70))
	testing.expect(t,!a.running)
	testing.expect_value(t,retarget(&a,{190,false},2,0),f32(2))
	testing.expect(t,!a.running)
}

@(test)
split_bounds_and_restoration :: proc(t:^testing.T) {
	opt:=Split_Options{min_left=120,min_right=80,max_left=260,max_right=180}
	for width in ([]f32{0,4,9,109,209,229,400,449,700}) {
		for ratio in ([]f32{-1,0,0.5,1,2}) {
			l,d,r:=split_sizes(width,ratio,opt)
			testing.expect(t,l>=0 && r>=0 && l+d+r<=width+0.01)
			if width>=209 { testing.expect(t,l>=120 && r>=80 && l<=260 && r<=180) }
			if width==109 { testing.expect(t,math.abs(l-60)<0.01 && math.abs(r-40)<0.01) }
		}
	}
	view :: proc(mode:Split_Mode,ctx:^Build_Context(int))->Widget(int) {
		return split_pane(ctx,button(ctx,"left",1),button(ctx,"right",2),0.6,
			proc(v:f32)->int{return int(v*100)},key=44,options=Split_Options{min_left=120,min_right=80,mode=mode})
	}
	s:Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	for i in 0..<3 {
		draw_session(&s,Split_Mode.Maximize_Right,view,theme.LIGHT,{0,0,119,80},no_paint)
		testing.expect_value(t,s.frame.nodes[2].layout.bounds.w,f32(0))
		testing.expect(t,!s.frame.nodes[1].interactive || s.frame.nodes[1].widget.disabled)
		for c in s.frame.controls { testing.expect(t,c.role!=.Divider) }
		draw_session(&s,Split_Mode.Normal,view,theme.LIGHT,{0,0,409,80},no_paint)
		testing.expect(t,math.abs(s.frame.nodes[1].layout.bounds.w-240)<0.01)
		testing.expect_value(t,resize_value(s.frame.nodes[2],0),f32(0.3))
		testing.expect_value(t,resize_value(s.frame.nodes[2],1),f32(0.8))
	}
}

@(test)
focus_request_restore_and_fallback :: proc(t:^testing.T) {
	S :: struct { h:^Focus_Handle, dialog,disabled:bool }
	view :: proc(s:S,ctx:^Build_Context(int))->Widget(int) {
		open:=button(ctx,"translated",1,key=11,disabled=s.disabled)
		panel:=card(ctx,{button(ctx,"one",3,key=13),button(ctx,"two",4,key=14)})
		root:=column(ctx,{button(ctx,"fallback",2,key=12),dialog(ctx,open,panel,s.dialog,0)})
		root.focus_handle=s.h
		return root
	}
	h:Focus_Handle
	s:Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	r:=core.Rect{0,0,480,280}
	request_focus(&h,11)
	draw_session(&s,S{&h,false,false},view,theme.LIGHT,r,no_paint)
	testing.expect(t,h.result==.Focused && h.key==11 && h.revision==1)
	draw_session(&s,S{&h,false,false},view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.revision,u64(1))
	request_focus(&h,11)
	draw_session(&s,S{&h,true,false},view,theme.LIGHT,r,no_paint)
	testing.expect(t,h.result==.Unavailable && h.key==13)
	_ = input_session(&s,{kind=.Key,key=.Tab,shift=true})
	draw_session(&s,S{&h,true,false},view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.key,core.ID(14))
	draw_session(&s,S{&h,false,true},view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.key,core.ID(12))
}

@(test)
scroll_anchor_reflow_jump_and_stationary_pointer :: proc(t:^testing.T) {
	S :: struct { h:^Scroll_Handle, rows:^[8]Row_Interaction, first,end:int, height:f32 }
	view :: proc(s:S,ctx:^Build_Context(int))->Widget(int) {
		items:=make([]Widget(int),s.end-s.first,ctx.allocator)
		for &item,i in items {
			j:=i+s.first
			item=row(ctx,{button(ctx,"a",1),button(ctx,"b",2)},2)
			item.key=core.ID(j+1)
			item.box.height=core.fixed(s.height)
			item.row_interaction=&s.rows[j]
		}
		list:=scroll_view(ctx,column(ctx,items,align=.Stretch),key=99)
		list.scroll_handle=s.h
		return list
	}
	h:=Scroll_Handle{preserve_anchor=true,stick_to_end=true}
	rows:[8]Row_Interaction
	s:Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	r:=core.Rect{0,0,300,80}
	model:=S{&h,&rows,2,7,40}
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.metrics,Scroll_Metrics{120,80,0})
	_ = input_session(&s,{kind=.Move,x=5,y=10})
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect(t,rows[5].hovered && rows[5].revision==1 && h.revision==1)
	_ = input_session(&s,{kind=.Move,x=55,y=10})
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,rows[5].revision,u64(1))
	_ = input_session(&s,{kind=.Wheel,x=5,y=10,wheel=-40})
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect(t,!rows[5].hovered && rows[4].hovered)
	model.first,model.end=0,8
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect(t,rows[4].hovered && h.metrics.offset==160 && h.metrics.remaining==80)
	model.height=44
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.metrics.offset,f32(176))
	jump_scroll(&h,.Item,3)
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.metrics.offset,f32(88))
	focused:=s.frame.nodes[9].id
	testing.expect(t,surface_focus(&s,focused))
	jump_scroll(&h,.Start)
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.metrics.offset,f32(0))
	testing.expect_value(t,s.navigation.scene.interaction.focused,focused)
	jump_scroll(&h,.End)
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect_value(t,h.metrics.remaining,f32(0))
	model.end=3
	draw_session(&s,model,view,theme.LIGHT,r,no_paint)
	testing.expect(t,!rows[6].hovered && !rows[7].hovered)
}

@(test)
suggestion_selection_tracks_keys :: proc(t:^testing.T) {
	sel:Selection
	options:=[3]Choice(int){{key=1},{key=2,disabled=true},{key=3}}
	testing.expect_value(t,select_choice(&sel,options[:]),0)
	testing.expect_value(t,select_choice(&sel,options[:],1),2)
	options[0],options[2]=options[2],options[0]
	testing.expect_value(t,select_choice(&sel,options[:]),0)
	testing.expect_value(t,select_choice(&sel,options[:],-1),2)
	testing.expect_value(t,select_choice(&sel,options[:2]),0)
	testing.expect_value(t,select_choice(&sel,options[1:2]),-1)
	testing.expect_value(t,select_choice(&sel,options[:0],1),-1)
	testing.expect_value(t,sel.active,core.ID(0))
}

@(test)
panel_corner_and_shadow_scissors :: proc(t:^testing.T) {
	Record :: struct { clip:core.Rect, corner,middle,shadow:bool }
	rec:Record
	canvas:=test_canvas()
	canvas.user=&rec
	canvas.set_clip=proc(c:^Canvas,r:core.Rect){ (cast(^Record)c.user).clip=r }
	canvas.fill=proc(c:^Canvas,_:core.Rect,_:theme.Color) {
		log:=cast(^Record)c.user
		log.corner ||= core.contains(log.clip,10.5,10.5)
		log.middle ||= core.contains(log.clip,50,30)
	}
	canvas.fill_rounded=proc(c:^Canvas,r:core.Rect,_:f32,_:theme.Color) {
		log:=cast(^Record)c.user
		log.shadow ||= r.x<10 && log.clip.x<10
	}
	tokens:=theme.LIGHT
	parent:=View_Node(int){canvas=&canvas,colors=&tokens}
	parent.widget.panel=theme.Panel_Style{clip=true,radius=12,fill=tokens.colors.surface,shadow=tokens.colors.ink}
	parent.layout.bounds={10,10,80,40}
	parent.layout.clip=parent.layout.bounds
	parent.layout.inherited_clip={0,0,120,70}
	child:=View_Node(int){parent=&parent,canvas=&canvas,colors=&tokens}
	child.layout=parent.layout
	child.widget.background=tokens.colors.accent
	paint_node(&parent,{})
	testing.expect(t,!rec.shadow)
	paint_clipped(&child,{},child.layout.clip,&parent)
	testing.expect(t,!rec.corner && rec.middle)
	parent.widget.panel=theme.Panel_Style{radius=12,shadow=tokens.colors.ink,elevation=5}
	paint_node(&parent,{})
	testing.expect(t,rec.shadow && parent.layout.bounds==child.layout.bounds)
}

@(test)
divider_style_separates_line_and_hit_area :: proc(t:^testing.T) {
	view :: proc(_:int,c:^Build_Context(int))->Widget(int) {
		p:=c.theme.colors
		return split_pane(c,text(c,"A"),text(c,"B"),0.5,proc(_:f32)->int{return 0},
			options=Split_Options{divider={hit_width=15,thickness=1,normal=p.border,hover=p.ink,dragging=p.muted}})
	}
	s:Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	draw_session(&s,0,view,theme.LIGHT,{0,0,415,180},no_paint)
	bar:=s.frame.nodes[2]
	testing.expect_value(t,bar.layout.bounds.w,f32(15))
	_,hover,width:=divider_appearance(bar,{hovered=bar.id})
	_,drag,_:=divider_appearance(bar,{hovered=bar.id,pressed=bar.id})
	testing.expect_value(t,width,f32(1))
	testing.expect_value(t,hover,theme.LIGHT.colors.ink)
	testing.expect_value(t,drag,theme.LIGHT.colors.muted)
}

@(test)
list_identity_survives_reorder_filter_and_reload :: proc(t:^testing.T) {
	Model :: struct { ids:[3]int, count, revision:int, rows:[4]Row_Interaction, tiled:bool }
	build :: proc(c:^Build_Context(int),i:int,data:rawptr)->Widget(int) {
		m:=cast(^Model)data
		id:=m.ids[i]
		item:=button(c,"Chat",id+10*m.revision,key=core.ID(id))
		item.row_interaction=&m.rows[id]
		return item
	}
	view :: proc(m:^Model,c:^Build_Context(int))->Widget(int) {
		if !m.tiled { return virtual_list(c,m.count,24,build,m,key=100) }
		return tiled_list(c,m.count,24,build,proc(_, _:int,data:rawptr)->u64 {
			return u64((cast(^Model)data).revision)
		},m,key=100)
	}
	for tiled in ([2]bool{false,true}) {
		s:Session(int)
		init_session(&s,{}, {},test_canvas(),{})
		defer destroy_session(&s)
		m:=Model{ids={1,2,3},count=3,tiled=tiled}
		r:=core.Rect{0,0,240,96}
		draw_session(&s,&m,view,theme.LIGHT,r,no_paint)
		first:=s.frame.controls[0].id
		_ = input_session(&s,{kind=.Move,x=4,y=8})
		testing.expect(t,surface_focus(&s,first))
		draw_session(&s,&m,view,theme.LIGHT,r,no_paint)
		testing.expect(t,m.rows[1].hovered && m.rows[1].focus_within)
		m.ids,m.revision={2,1,3},1
		draw_session(&s,&m,view,theme.LIGHT,r,no_paint)
		testing.expect(t,m.rows[2].hovered && !m.rows[1].hovered && m.rows[1].focus_within)
		testing.expect_value(t,s.frame.controls[1].id,first)
		m.ids,m.count,m.revision={3,0,0},1,2
		draw_session(&s,&m,view,theme.LIGHT,r,no_paint)
		testing.expect(t,!m.rows[1].focus_within && !m.rows[2].hovered && m.rows[3].hovered)
		testing.expect(t,&m.rows[1] not_in s.observed && &m.rows[2] not_in s.observed)
		m.ids,m.count,m.revision={1,3,2},3,3
		draw_session(&s,&m,view,theme.LIGHT,r,no_paint)
		testing.expect_value(t,s.frame.by_id[first].widget.on_press.? or_else -1,31)
	}
}
