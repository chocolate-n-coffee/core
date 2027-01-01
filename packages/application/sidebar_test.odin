#+build !js
package application

import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
sidebar_view :: proc(options: Sidebar_Options, ctx: ^Build_Context(int)) -> Widget(int) {
	items: [40]Choice(int)
	for &item,i in items { item = {label="Inbox",message=i,key=core.ID(i+1),selected=i==1} }
	return scaffold(ctx,text(ctx,"Body"),navigation=sidebar(ctx,"MAIL",items[:],key=77,options=options),presets=false)
}

@(private)
draw_sidebar :: proc(s: ^Session(int), width:f32 = 960, options: Sidebar_Options = {}) {
	s.canvas.measure_wrapped = proc(_: ^Canvas, _:string,size,width:f32,_:core.Typeface)->core.Size { return {width,size} }
	draw_session(s,options,sidebar_view,theme.LIGHT,{0,0,width,480},proc(_:Surface_Node(int))->bool { return false })
}

@(test)
sidebar_preserves_mode_width_scroll_and_labels :: proc(t:^testing.T) {
	s: Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	s.clock.reduced_motion = true
	draw_sidebar(&s)
	testing.expect_value(t,s.frame.shell.views[.Navigation].w,f32(240))
	testing.expect(t,input_session(&s,{kind=.Wheel,x=30,y=200,wheel=100}))
	testing.expect(t,click(&s,SIDE_COLLAPSE))
	draw_sidebar(&s)
	testing.expect_value(t,s.frame.shell.views[.Navigation].w,f32(56))
	testing.expect(t,!s.sidebar.animating && s.frame.by_id[SIDE_RESIZE]==nil)
	testing.expect_value(t,s.scroll[s.sidebar.scroll].offset,f32(100))
	found := false
	for node in s.frame.nodes {
		if node.widget.selected {
			found = node.widget.display=="I" && node.widget.hint=="Inbox" && node.widget.label=="Inbox"
		}
	}
	testing.expect(t,found)
	testing.expect(t,native_session(&s,{kind=.Key_Down,keycode='b',modifiers={.Super}}))
	s.frame_number = 359
	draw_sidebar(&s)
	testing.expect_value(t,s.frame.shell.views[.Content].w,f32(960))
	testing.expect(t,click(&s,SIDE_TOGGLE))
	draw_sidebar(&s)
	testing.expect_value(t,s.frame.shell.views[.Navigation].w,f32(56))
	testing.expect_value(t,s.scroll[s.sidebar.scroll].offset,f32(100))
	testing.expect(t,click(&s,SIDE_COLLAPSE))
	draw_sidebar(&s)
	testing.expect_value(t,s.frame.shell.views[.Navigation].w,f32(240))
}

@(test)
sidebar_drag_keyboard_reset_and_drawer :: proc(t:^testing.T) {
	s: Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	draw_sidebar(&s)
	testing.expect(t,native_session(&s,{kind=.Pointer_Down,button=.Left,x=236,y=140,clicks=1}))
	testing.expect(t,native_session(&s,{kind=.Pointer_Move,buttons={.Left},x=296}))
	_ = native_session(&s,{kind=.Pointer_Up,button=.Left})
	draw_sidebar(&s)
	testing.expect_value(t,s.sidebar.width,f32(300))
	testing.expect(t,native_session(&s,{kind=.Key_Down,key=.Right}))
	draw_sidebar(&s)
	testing.expect_value(t,s.sidebar.width,f32(308))
	draw_sidebar(&s,480)
	testing.expect(t,s.sidebar.geometry.drawer && s.frame.shell.views[.Navigation].w==0)
	testing.expect(t,click(&s,core.NAV_TRIGGER))
	draw_sidebar(&s,480)
	testing.expect_value(t,s.frame.shell.drawer,core.Drawer.Navigation)
	testing.expect(t,input_session(&s,{kind=.Key,key=.Escape}))
	draw_sidebar(&s)
	testing.expect_value(t,s.sidebar.width,f32(308))
	testing.expect(t,native_session(&s,{kind=.Pointer_Down,button=.Left,x=304,y=140,clicks=2}))
	draw_sidebar(&s)
	testing.expect_value(t,s.sidebar.width,f32(240))
}

@(test)
sidebar_respects_options_and_motion :: proc(t:^testing.T) {
	s: Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	draw_sidebar(&s,options={width=260,collapsible=false,resizable=false})
	testing.expect(t,s.sidebar.width==260 && s.frame.by_id[SIDE_COLLAPSE]==nil && s.frame.by_id[SIDE_RESIZE]==nil)
	testing.expect(t,click(&s,SIDE_TOGGLE))
	s.sidebar.lead_ms = 16
	s.clock.now_ms = 10_000
	draw_sidebar(&s)
	testing.expect(t,s.sidebar.width < 260 && s.sidebar.width > 240)
	s.clock.now_ms += 56
	draw_sidebar(&s)
	testing.expect(t,s.sidebar.animating && s.sidebar.width==130)
	s.clock.now_ms += 72
	draw_sidebar(&s)
	testing.expect(t,!s.sidebar.animating && s.sidebar.width==0)
}

@(test)
sidebar_first_frame_and_reversal :: proc(t: ^testing.T) {
	s: Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	s.sidebar.lead_ms = 17
	draw_sidebar(&s)
	testing.expect(t,click(&s,SIDE_COLLAPSE))
	draw_sidebar(&s)
	testing.expect(t,s.sidebar.width < 240 && s.sidebar.width > 56)
	s.clock.now_ms += 70
	draw_sidebar(&s)
	mid := s.sidebar.width
	testing.expect(t,click(&s,SIDE_COLLAPSE))
	draw_sidebar(&s)
	testing.expect(t,s.sidebar.width > mid && s.sidebar.width < 240)
	for n in s.frame.nodes {
		if n.widget.kind != .Menu_Item { continue }
		testing.expect(t,n.layout.bounds.w > s.sidebar.width)
		testing.expect(t,n.layout.clip.x+n.layout.clip.w <= s.sidebar.width)
		break
	}
	s.clock.now_ms += 300
	draw_sidebar(&s)
	testing.expect(t,!s.sidebar.animating && s.sidebar.width==240)
}

@(test)
custom_sidebar_preserves_slots_and_rail :: proc(t:^testing.T) {
	view :: proc(rail:bool,c:^Build_Context(int))->Widget(int) {
		compact: Maybe(Widget(int))
		if rail { compact=button(c,"Rail",4) }
		side:=sidebar_container(c,button(c,"Content",2),header=button(c,"Header",1),
			footer=button(c,"Footer",3),compact=compact,options={width=280,collapsed_width=64})
		return scaffold(c,text(c,"Body"),navigation=side,presets=false)
	}
	s:Session(int)
	init_session(&s,{}, {},test_canvas(),{})
	defer destroy_session(&s)
	s.clock.reduced_motion=true
	for i in 0..<3 {
		draw_session(&s,i!=0,view,theme.LIGHT,{0,0,960,480},no_paint)
		testing.expect_value(t,s.sidebar.width,f32(64 if i==2 else 280))
		found:=0
		for n in s.frame.nodes {
			if id,ok:=n.widget.on_press.?; ok { found=found*10+id }
		}
		testing.expect_value(t,found,4 if i==2 else 123)
		if i==0 { testing.expect(t,s.frame.by_id[SIDE_COLLAPSE]==nil) }
		if i==1 { testing.expect(t,click(&s,SIDE_COLLAPSE)) }
	}
}
