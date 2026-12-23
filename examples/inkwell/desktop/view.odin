package main

import "core:fmt"
import "core:strings"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

mark :: proc(canvas:^app.Canvas,r:core.Rect,t:^theme.Theme,_:rawptr) {
	canvas->fill_rounded(r,7,t.colors.ink)
	for i in 0..<3 {
		canvas->fill_rounded({r.x+6,r.y+7+f32(i)*5,14 if i<2 else 8,2},1,t.colors.canvas)
	}
}

link :: proc(c:^Ctx,label,action:string) -> Widget {
	w:=app.button(c,label,{kind=action},variant=.Ghost)
	w.kind=.Menu_Item
	return w
}

Post_Row :: struct { title: string, index: int, selected: bool }
Post_List :: struct { heights: core.Sum_Tree, rows: [dynamic]Post_Row }

post_row :: proc(c: ^Ctx, index: int, data: rawptr) -> Widget {
	post := (cast(^Post_List)data).rows[index]
	line := app.button(c,post.title,{kind="get",index=post.index},key=core.ID(post.index+100),
		variant=.Ghost,selected=post.selected,children={app.text(c,post.title,14)})
	line.box.padding = core.inset(8)
	return line
}

sidebar :: proc(s:Model,c:^Ctx) -> Widget {
	p:=c.theme.colors
	items:=make([dynamic]Widget,0,16,c.allocator)
	append(&items,app.row(c,{app.sized(app.custom_canvas(c,mark),core.fixed(26),core.fixed(26)),app.text(c,"Inkwell",20)},gap=8),app.button(c,"+   New post",{kind="new"},variant=.Outline))
	if s.connected {
		append(&items,app.text_field(c,s.query,proc(v:string)->Event{return {kind="query",value=v}},"Search posts",key=71))
		bar:[3]Widget
		for label,i in ([3]string{"All","Drafts","Live"}) {
			bar[i]=app.expanded(app.button(c,label,{kind="filter",index=i},variant=.Ghost,selected=s.filter==i))
		}
		append(&items,app.sized(app.row(c,bar[:]),core.grow(),core.fixed(32)))
		list := new(Post_List,c.allocator)
		list.rows = make([dynamic]Post_Row,0,len(s.posts),c.allocator)
		q := strings.to_lower(s.query,c.allocator)
		for post,i in s.posts {
			if s.filter==1 && post.status!="draft" || s.filter==2 && post.status!="published" {continue}
			if q!="" && !strings.contains(strings.to_lower(post.title,c.allocator),q) {continue}
			append(&list.rows,Post_Row{strings.clone(post.title,c.allocator),i,post.id==s.id})
		}
		if len(list.rows)>0 {
			list.heights = core.make_sum_tree(len(list.rows),34,c.allocator)
			revision := s.posts_revision+s.query_revision+s.filter_revision+u64(s.generation)
			append(&items,app.expanded(app.indexed_list(c,&list.heights,revision,post_row,list,key=72)))
		} else {
			append(&items,app.expanded(app.text(c,"No matching posts",14,color=p.muted)))
		}
		append(&items,link(c,"Refresh posts","list"))
	} else {
		append(&items,app.text(c,"Workspace",14,color=p.muted),
			app.text(c,"Create an owner account in EmDash Admin, then connect your blog.",14,wrap=true,color=p.muted),
			app.expanded(Widget{kind=.Container}))
	}
	append(&items,link(c,"View blog","blog"),
		link(c,"EmDash Admin","admin"),app.separator(c))
	if s.connected {
		append(&items,app.text(c,"Local development" if s.dev else "EmDash session",13,color=p.muted),
			app.button(c,"Disconnect" if s.dev else "Sign out",{kind="logout"}))
	} else { append(&items,app.button(c,"Connect EmDash",{kind="connect"},variant=.Primary)) }
	return app.sized(app.surface(app.column(c,items[:],gap=12,padding=core.inset(16),align=.Stretch),p.sidebar),core.fixed(248),core.grow())
}

reader :: proc(s:Model,c:^Ctx) -> Widget {
	lines:=make([dynamic]Widget,0,16,c.allocator)
	append(&lines,app.text(c,s.title,32,wrap=true))
	body:=s.body
	for line in strings.split_iterator(&body,"\n") {
		value,size:=line,f32(17)
		if strings.has_prefix(line,"# ") {value,size=line[2:],26}
		if strings.has_prefix(line,"## ") {value,size=line[3:],22}
		if strings.has_prefix(line,"- ") {value=fmt.aprintf("•  %s",line[2:],allocator=c.allocator)}
		append(&lines,app.text(c,value,size,wrap=true))
	}
	return app.scroll_view(c,app.column(c,lines[:],gap=8,align=.Stretch))
}

view :: proc(s:Model,c:^Ctx)->Widget {
	p:=c.theme.colors
	busy:=s.pending!=""
	title:=app.text_field(c,s.title,proc(v:string)->Event{return {kind="title",value=v}},"Post title",key=core.ID(200+s.generation*2),disabled=busy)
	title.font_size=28
	body:=app.textarea(c,s.body,proc(v:string)->Event{return {kind="body",value=v}},"Start writing in Markdown…",key=core.ID(201+s.generation*2),disabled=busy)
	body.font_size=17
	tokens:=c.theme
	tokens.colors.surface=p.canvas
	tokens.colors.border=p.canvas
	tokens.colors.hover=p.canvas
	editor:=app.theme_scope(app.column(c,{app.sized(title,core.grow(),core.fixed(52)),app.expanded(body)},gap=12,align=.Stretch),tokens)
	if s.reading { editor=reader(s,c) }
	heading:=s.title if s.title!="" else "Untitled post"
	top:=app.row(c,{
		app.text(c,"Posts   /",14,color=p.muted),app.expanded(app.text(c,heading,15)),
		app.button(c,"Edit" if s.reading else "Preview",{kind="preview"},variant=.Ghost),
		app.button(c,"Save draft",{kind="save"},variant=.Outline,disabled=busy || s.id!="" && !s.dirty),
		app.button(c,"Publish",{kind="confirm"},variant=.Primary,disabled=busy || s.id=="" || s.dirty || s.status=="published"),
	},gap=9)
	info:=s.message
	if !s.connected && info=="" && !s.dirty { info="Connect to EmDash to save this draft." }
	if info=="" {info="Unsaved changes" if s.dirty else ("New draft" if s.status=="" else s.status)}
	if busy {info="Approve the code in your browser…" if s.pending=="login" else "Working…"}
	words:=len(strings.fields(s.body,c.allocator))
	bottom:=app.row(c,{app.expanded(app.text(c,info,13,color=p.muted)),app.text(c,fmt.aprintf("%d words",words,allocator=c.allocator),13,color=p.muted)})
	main:=app.column(c,{top,app.separator(c),app.expanded(app.padding(c,30,editor)),app.separator(c),bottom},
		gap=14,padding=core.inset(18),align=.Stretch)
	rail := app.retained(c, 1, {u64(s.connected), u64(s.dev), s.posts_revision,
		s.query_revision, u64(s.filter), u64(s.generation)}, s, sidebar)
	root:=app.row(c,{rail,app.expanded(main)},align=.Stretch)
	cancel:=Event{kind="cancel"}
	switch s.modal {
	case "connect":
		panel:=app.card(c,{
			app.text(c,"Connect to EmDash",23),
			app.text(c,"Set up your blog in EmDash Admin first. Authorize Inkwell in your browser or resume a saved session.",14,wrap=true,color=p.muted),
			app.button(c,"Sign in with browser",{kind="login"},variant=.Primary,disabled=busy),
			app.button(c,"Resume session",{kind="resume"},disabled=busy),
			app.button(c,"Local development",{kind="local"},disabled=busy),
			app.text(c,info,13,wrap=true,color=p.muted),
			app.button(c,"Cancel",cancel,variant=.Ghost,disabled=busy),
		})
		panel.box.align=.Stretch
		return app.dialog(c,root,panel,true,cancel)
	case "confirm": return app.alert_dialog(c,root,true,"Publish post?",heading,cancel,Event{kind="publish"},"Publish now")
	case "close": return app.alert_dialog(c,root,true,"Close without saving?","Your unsaved edits will be lost.",cancel,Event{kind="quit"},"Close")
	case "discard": return app.alert_dialog(c,root,true,"Discard changes?","Your unsaved edits will be lost.",cancel,Event{kind="reset"},"Discard")
	}
	return root
}
