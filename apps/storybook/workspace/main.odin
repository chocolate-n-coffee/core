package main

import "core:fmt"
import "core:strings"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Example :: enum { Feed, Focus, Surfaces, Rows, Motion, Commands, Split }
titles := [Example]string{.Feed="Feed",.Focus="Focus",.Surfaces="Surfaces",.Rows="Rows",.Motion="Motion",.Commands="Commands",.Split="Split"}
Action :: enum { Show, Add, Prepend, Resume, Start, Focus, Open, Nested, Close, Back,
	Edit, Toggle, Choose, Toggle_Row, Mode, Resize, Narrow }
Event :: struct { action:Action, index:int, ratio:f32, text:string }
Model :: struct {
	page:Example,
	first,last,depth,chosen,row:int,
	data:[256]byte,
	length:int,
	open,narrow:bool,
	ratio:f32,
	mode:app.Split_Mode,
}

// Presentation state belongs to this Storybook window, outside actor history.
Presentation :: struct {
	feed:app.Scroll_Handle,
	last_tick:u64,
	streamed:int,
	focus:app.Focus_Handle,
	rows:[20]app.Row_Interaction,
	selection,commands:app.Selection,
	sidebar,composer:app.Transition,
}
ui := Presentation{feed={preserve_anchor=true,stick_to_end=true}}
Widget :: app.Widget(Event)
Context :: app.Build_Context(Event)

update :: proc(before:Model,e:Event) -> (Model,Maybe(int)) {
	s:=before
	switch e.action {
	case .Show: s.page,s.open,s.depth,s.row=Example(e.index),false,0,0
	case .Add: s.last+=1
	case .Prepend: s.first-=4
	case .Resume: app.jump_scroll(&ui.feed,.End)
	case .Start: app.jump_scroll(&ui.feed,.Start)
	case .Focus: app.request_focus(&ui.focus,100)
	case .Open: s.depth=1
	case .Nested: s.depth=2
	case .Back: s.depth=1
	case .Close: s.depth,s.open=0,false
	case .Edit:
		if len(e.text)<=len(s.data) { s.length=copy(s.data[:],transmute([]byte)e.text) }
	case .Toggle: s.open=!s.open
	case .Choose: s.chosen,s.depth,s.open=e.index,0,false
	case .Toggle_Row: s.row=e.index if s.row!=e.index else 0
	case .Mode: s.mode=app.Split_Mode(e.index)
	case .Resize: s.ratio=e.ratio
	case .Narrow: s.narrow=!s.narrow
	}
	return s,nil
}

edit :: proc(text:string) -> Event { return {action=.Edit,text=text} }
button :: proc(ctx:^Context,label:string,action:Action,key:core.ID=0,index:int=0) -> Widget {
	return app.button(ctx,label,Event{action=action,index=index},key=key)
}
view :: proc(s:Model,ctx:^Context) -> Widget {
	tabs:[len(titles)]Widget
	for label,page in titles {
		tabs[int(page)]=app.button(ctx,label,Event{action=.Show,index=int(page)},key=10+core.ID(page),selected=page==s.page)
	}
	content:=story(s,ctx)
	content.key=200+core.ID(s.page)
	root:=app.column(ctx,{app.text(ctx,"Workspace stories",22),app.row(ctx,tabs[:],6),app.expanded(content)},16,core.inset(20),.Stretch)
	root.focus_handle=&ui.focus
	return root
}

story :: proc(s:Model,ctx:^Context) -> Widget {
	p:=ctx.theme.colors
	data:=s.data
	draft:=string(data[:s.length])
	switch s.page {
	case .Feed:
		if s.open && ctx.clock.now_ms>=ui.last_tick+650 {
			ui.streamed+=1
			ui.last_tick=ctx.clock.now_ms
		}
		items:=make([]Widget,s.last+ui.streamed-s.first,ctx.allocator)
		for &item,i in items {
			number:=s.first+i
			item=app.text(ctx,fmt.aprintf("Message %d",number,allocator=ctx.allocator))
			item.key=core.ID(number+1000000)
			item.box.height=core.fixed(36)
		}
		feed:=app.scroll_view(ctx,app.column(ctx,items[:]),key=301)
		feed.scroll_handle=&ui.feed
		status:="Following" if ui.feed.metrics.remaining<1 else "Paused"
		return app.column(ctx,{app.row(ctx,{button(ctx,"Stream",.Toggle),button(ctx,"Prepend",.Prepend),button(ctx,"Append",.Add),
			button(ctx,"Start",.Start),button(ctx,"Resume",.Resume),app.text(ctx,status)},8),feed},10,align=.Stretch)
	case .Focus:
		inner:=app.card(ctx,{button(ctx,"Back",.Back,105)})
		outer:=app.card(ctx,{app.text_field(ctx,draft,edit,"Search",key=102),
			app.dialog(ctx,button(ctx,"More",.Nested,103),inner,s.depth==2,Event{action=.Back}),
			button(ctx,"Done",.Close,104)})
		return app.column(ctx,{app.textarea(ctx,draft,edit,"Composer",key=100),
			button(ctx,"Focus composer",.Focus,106),app.dialog(ctx,button(ctx,"Search dialog",.Open,101),
			outer,s.depth>0,Event{action=.Close})},10)
	case .Surfaces:
		panel:=theme.Panel_Style{fill=p.sidebar,radius=18,clip=true}
		nav:=app.panel(app.column(ctx,{app.surface(app.padding(ctx,12,app.text(ctx,"Navigation")),p.hover)},align=.Stretch),panel)
		panel.fill=p.surface
		body:=app.panel(app.card(ctx,{app.text(ctx,"Content")}),panel)
		panel.border,panel.border_width=p.border,1
		tools:=app.panel(app.card(ctx,{app.text(ctx,"Tools")}),panel)
		panel.elevation,panel.shadow=5,{0,0,0,35}
		popup:=app.panel(app.card(ctx,{button(ctx,"Dismiss",.Close)}),panel)
		return app.column(ctx,{app.sized(app.row(ctx,{app.expanded(nav),app.expanded(body),app.expanded(tools)},10,.Stretch),
			core.grow(),core.fixed(128)),app.popover(ctx,button(ctx,"Raise popup",.Open),popup,s.depth>0,Event{action=.Close})},12)
	case .Rows:
		items:[20]Widget
		for &item,i in items {
			h:=&ui.rows[i]
			label:=fmt.aprintf("Conversation %d",i+1,allocator=ctx.allocator)
			visible:=h.hovered || h.focus_within || s.row==i+1
			trailing:=app.text(ctx,"09:42")
			if visible { trailing=button(ctx,"Actions",.Toggle_Row,core.ID(500+i),i+1) }
			line:=app.row(ctx,{app.sized(button(ctx,label,.Toggle_Row,core.ID(400+i),i+1),core.grow()),trailing},10)
			line.box.height=core.fixed(42)
			item=app.column(ctx,{line},align=.Stretch)
			if s.row==i+1 { item=app.column(ctx,{line,button(ctx,"Dismiss actions",.Toggle_Row,core.ID(600+i),i+1)},align=.Stretch) }
			item.key,item.row_interaction=core.ID(700+i),h
		}
		return app.scroll_view(ctx,app.column(ctx,items[:],4,align=.Stretch),key=302)
	case .Motion:
		w:=app.retarget(&ui.sidebar,ctx.clock,240 if s.open else 90,360)
		h:=app.retarget(&ui.composer,ctx.clock,125 if s.open else 44,240)
		side:=app.sized(app.surface(app.text(ctx,"Sidebar"),p.hover),core.fixed(w),core.fixed(165))
		entry:=app.sized(app.textarea(ctx,draft,edit,"Message",key=805),core.grow(),core.fixed(h))
		return app.column(ctx,{button(ctx,"Toggle sidebar",.Toggle),app.row(ctx,{side,entry},12,.End)},12,align=.Stretch)
	case .Commands:
		choices:=make([dynamic]app.Choice(Event),ctx.allocator)
		for i in 1..=12 {
			label:=fmt.aprintf("Command %d",i,allocator=ctx.allocator)
			if !strings.contains(label,draft) { continue }
			append(&choices,app.Choice(Event){label=label,key=core.ID(i),message={action=.Choose,index=i},disabled=i==2})
		}
		field:=app.text_field(ctx,draft,edit,"Inline search",key=901)
		parts:=app.suggestion_parts(ctx,field,choices[:],&ui.selection,Event{action=.Close})
		inline:=app.column(ctx,{parts.field,parts.results},4,align=.Stretch)
		if !s.open { inline=app.column(ctx,{field},align=.Stretch) }
		search:=app.text_field(ctx,draft,edit,"Search commands",key=902)
		palette:=app.command_palette(ctx,button(ctx,"Palette",.Open,903),search,choices[:],s.depth>0,Event{action=.Close},&ui.commands)
		return app.column(ctx,{app.row(ctx,{palette,button(ctx,"Suggestions",.Toggle)},10),inline,
			app.text(ctx,fmt.aprintf("Chosen %d",s.chosen,allocator=ctx.allocator))},10,align=.Stretch)
	case .Split:
		controls:=app.row(ctx,{button(ctx,"Narrow",.Narrow),button(ctx,"Collapse",.Mode,index=2),
			button(ctx,"Maximize",.Mode,index=4),button(ctx,"Restore",.Mode)},6)
		tools:=app.text(ctx,"Tools",wrap=true)
		tools.integration_id="tools-panel"
		tools.line_height=28
		layout:=app.split_pane(ctx,app.surface(app.textarea(ctx,draft,edit,"Chat",key=904),p.surface),
			app.surface(tools,p.hover),s.ratio,proc(r:f32)->Event{return {action=.Resize,ratio=r}},
			key=905,options=app.Split_Options{min_left=200,max_left=680,min_right=160,max_right=440,mode=s.mode,divider={thickness=1,hover=p.focus}})
		layout.box.width=core.fixed(285) if s.narrow else core.grow()
		layout.box.height=core.fixed(180)
		return app.column(ctx,{controls,layout},10)
	}
	return {}
}

main :: proc() {
	if !app.run(app.Application(Model,Event,int){
		title="CNC Storybook · Workspace",width=900,height=620,
		initial={first=1,last=41,ratio=0.58},update=update,view=view,
		animate=proc(s:Model,_:app.Clock)->bool{return (s.page==.Feed && s.open) || (s.page==.Motion && (ui.sidebar.running || ui.composer.running))},
	}) { panic("Storybook startup failed") }
}
