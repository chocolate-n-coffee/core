package main

import "core:fmt"
import "core:strings"
import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Gallery :: struct {
	active, dark, disabled, open, checked, swapped, sorted, descending: bool,
	index, choice, variant: int,
	value: f32,
	search: [80]byte,
	length: int,
	input: [2048]byte,
	used: int,
	month,date: app.Date,
	color: theme.Color,
}

Demo :: enum { Show, Back, Search, Select, Theme, Disable, Open, Close, Check, Input, Value, Choose, Variant,
	Date, Month, Color, Swap, Sort, Native, File, Result, Reset }

demo :: proc(action: Demo, row := 0) -> Message { return {action=.Gallery, demo=action, row=row} }
change_input :: proc(q:string) -> Message { return {action=.Gallery,demo=.Input,query=q} }
change_value :: proc(v:f32) -> Message { return {action=.Gallery,demo=.Value,ratio=v} }
choose_date :: proc(d:app.Date) -> Message { return {action=.Gallery,demo=.Date,date=d} }
navigate_month :: proc(d:app.Date) -> Message { return {action=.Gallery,demo=.Month,date=d} }

set_input :: proc(g:^Gallery,q:string) {
	n := min(len(q),len(g.input))
	for n>0 && n<len(q) && q[n]&0xc0==0x80 { n-=1 }
	g.used = copy(g.input[:],transmute([]byte)q[:n])
}

gallery_update :: proc(s:Snapshot,m:Message) -> (Snapshot,Maybe(int)) {
	next := s
	g := &next.gallery
	next.palette = false
	switch m.demo {
	case .Show,.Select,.Reset:
		i := clamp(m.row,0,len(samples)-1) if m.demo != .Reset else g.index
		g^ = {active=true,index=i,dark=g.dark,value=0.62,month={2026,12,1},date={2026,12,23},search=g.search,length=g.length}
		if samples[i].name == "Code Editor" { set_input(g,example_code) }
		if samples[i].name == "Rich Text Editor" { set_input(g,"# Release notes\n- Offline mode\n- Fast search\n> Ready for review") }
		next.detached = false
	case .Back: g.active,next.detached = false,false
	case .Theme: g.dark = !g.dark
	case .Disable: g.disabled,g.open = !g.disabled,false
	case .Open: g.open = true
	case .Close: g.open = false
	case .Check: g.checked,g.open = !g.checked,false
	case .Value: g.value = m.ratio
	case .Choose: g.choice,g.open = m.row,false
	case .Input: set_input(g,m.query)
	case .Search:
		n := min(len(m.query),len(g.search))
		for n>0 && n<len(m.query) && m.query[n]&0xc0==0x80 { n-=1 }
		g.length = copy(g.search[:],transmute([]byte)m.query[:n])
	case .Variant: g.variant = m.row
	case .Date: g.date,g.open = m.date,false
	case .Month: g.month = m.date
	case .Color: g.color = m.color
	case .Swap: g.swapped = !g.swapped
	case .Sort: g.descending,g.sorted = g.sorted && !g.descending,true
	case .Native: return next, 10+g.choice
	case .File: return next, 1
	case .Result: set_input(g,m.query)
	}
	return next,nil
}

Action :: enum { Toggle, Commands, Close, Select, Resize, Query, Reset, Detach, Dock, Gallery }
Message :: struct { demo: Demo, date: app.Date, color: theme.Color, action: Action, row: int, ratio: f32, query: string }
Snapshot :: struct {
	gallery: Gallery,
	row: int,
	ratio: f32,
	inspector, palette, detached: bool,
	query: [128]byte,
	length: int,
}
Context :: app.Build_Context(Message)
Widget :: app.Widget(Message)

update :: proc(s: Snapshot, m: Message) -> (Snapshot, Maybe(int)) {
	next := s
	switch m.action {
	case .Gallery: return gallery_update(s,m)
	case .Toggle:
		next.inspector = !s.inspector
		next.detached = false
	case .Detach: next.detached = true
	case .Dock: next.detached = false
	case .Commands: next.palette = true
	case .Close:
	case .Select: next.row = m.row
	case .Resize: next.ratio = clamp(m.ratio,0.35,0.8)
	case .Query:
		next.length = copy(next.query[:], transmute([]byte)m.query)
		return next, nil
	case .Reset: next = {ratio = 0.67, inspector = true}
	}
	if m.action != .Commands { next.palette = false }
	next.length = 0
	return next, nil
}

gallery_view :: proc(s:Snapshot, parent:^Context) -> Widget {
	g := s.gallery
	local := parent^
	local.theme = theme.DARK if g.dark else theme.LIGHT
	ctx := &local
	t := ctx.theme
	search := g.search
	query := string(search[:g.length])
	filter := strings.to_lower(query,ctx.allocator)
	items := make([dynamic]app.Choice(Message),ctx.allocator)
	for sample,i in samples {
		if !strings.contains(strings.to_lower(sample.name,ctx.allocator),filter) { continue }
		append(&items,app.Choice(Message){label=sample.name,message=demo(.Select,i),key=core.ID(i+1),selected=i==g.index})
	}
	list := app.sidebar(ctx,fmt.aprintf("%d OF %d",len(items),len(samples),allocator=ctx.allocator),items[:],core.ID(500+g.length))
	left := app.column(ctx,{
		app.button(ctx,"Back to records",demo(.Back),variant=.Outline),
		app.text_field(ctx,query,proc(q:string)->Message {return {action=.Gallery,demo=.Search,query=q}},"Find component",901),
		app.expanded(list),
	},t.space.sm,core.inset(t.space.md),.Stretch)
	sample := samples[g.index]
	title := app.row(ctx,{
		app.sized(app.typography(ctx,sample.name,.Title),core.grow()),
		app.button(ctx,"Light theme" if g.dark else "Dark theme",demo(.Theme),variant=.Outline),
		app.button(ctx,"Reset example",demo(.Reset),variant=.Ghost),
	},t.space.sm)
	custom := sample_view(ctx,s)
	custom.disabled ||= g.disabled
	custom.key = core.ID(1000+g.index)
	preview := app.card(ctx,{custom})
	preview.box.align = .Center
	preview.box.justify = .Center
	if custom.box.width.kind == .Grow || sample.height > 0 && sample.name != "Aspect Ratio" { preview.box.align = .Stretch }
	preview.box.height = core.fixed(sample.height if sample.height>0 else 144)
	preview.box.clip = true
	variants := Widget{}
	switch sample.name {
	case "Button","Alert","Aspect Ratio","Bubble","Chart","Checkbox","Collapsible","Direction","Field","Label","Message","Message Scroller","Progress","Sheet","Switch","Toggle","Trace":
		variants = app.button_group(ctx,{
			app.button(ctx,"State A",demo(.Variant,0),variant=.Outline,selected=g.variant==0),
			app.button(ctx,"State B",demo(.Variant,1),variant=.Outline,selected=g.variant==1),
		})
	}
	controls := app.row(ctx,{
		app.checkbox(ctx,"Disabled",g.disabled,demo(.Disable)),
		variants,
		app.sized(app.text(ctx,""),core.grow()),
		app.badge(ctx,"Disabled" if g.disabled else "Active" if g.checked || g.variant==1 else "Default"),
	},t.space.sm)
	code := sample_source(sample.name)
	content := app.column(ctx,{title,app.typography(ctx,sample.help,.Muted),preview,controls,
		app.separator(ctx),app.typography(ctx,"Odin",.Heading),app.code_block(ctx,code,"apps/workbench/examples.odin"),
	},t.space.md,core.inset(t.space.lg),.Stretch)
	main := app.scroll_view(ctx,content,core.ID(2000+g.index))
	root := app.row(ctx,{app.sized(app.surface(left,t.colors.sidebar),core.fixed(230),core.grow()),app.expanded(main)},align=.Stretch)
	return app.theme_scope(app.surface(root,t.colors.canvas),t)
}

// Display the same source that built the live example.
sample_source :: proc(name:string) -> string {
	source := #load("examples.odin",string)
	key: [128]byte
	start := strings.index(source,fmt.bprintf(key[:],"case \"%s\":",name))
	if start < 0 { return "" }
	body := source[start+len(name)+8:]
	end := strings.index(body,"\n\tcase ")
	if end < 0 { end = strings.index(body,"\n\t}") }
	return strings.trim_space(body[:end]) if end >= 0 else ""
}
