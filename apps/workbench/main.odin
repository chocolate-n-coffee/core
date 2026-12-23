package main

import "core:fmt"
import "core:os"
import app "cnc:cnc_app"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"
import "core:time"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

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

commands := [?]app.Command(Message){
	{title = "Toggle inspector", message = {action = .Toggle}, keycode = 'i', modifiers = {.Super}},
	{title = "Reset workspace", message = {action = .Reset}, keycode = 'r', modifiers = {.Super}},
	{title = "Commands", message = {action = .Commands}, keycode = 'k', modifiers = {.Super}},
}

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

entry :: proc(ctx: ^Context, index: int, data: rawptr) -> Widget {
	selected := (cast(^int)data)^
	name := fmt.aprintf("Record %07d", index+1, allocator = ctx.allocator)
	item := app.button(ctx, name, {action = .Select, row = index}, key = core.ID(index+1),
		variant = .Ghost, selected = selected == index)
	item.source = "apps/workbench/main.odin#entry"
	return item
}

Chart :: struct { index: int, progress: f32 }

chart :: proc(canvas: ^app.Canvas, r: core.Rect, tokens: ^theme.Theme, data: rawptr) {
	chart_data := cast(^Chart)data
	selected := chart_data.index
	for i in 0..<12 {
		h := chart_data.progress * r.h * f32((selected + i*7)%13+1)/13
		w := r.w/12
		canvas->fill_rounded({r.x+f32(i)*w,r.y+r.h-h,max(1,w-3),h}, 3, tokens.colors.accent)
	}
}

inspector :: proc(s: Snapshot,ctx: ^Context) -> Widget {
	if s.gallery.active && s.detached {
		title := "Inspector"
		if samples[s.gallery.index].name == "Tab Bar" { title = "Team" if s.gallery.choice==1 else "Personal" }
		return app.dock_panel(ctx,title,app.text(ctx,"Shared with your team"),true,Message{action=.Dock})
	}
	data := new(Chart,ctx.allocator)
	data^ = {s.row, 1 if s.detached else app.transition(ctx.clock,0,400,0,1)}
	panel := app.card(ctx,{
		app.text(ctx,"INSPECTOR",size = 12,color = ctx.theme.colors.muted),
		app.text(ctx,fmt.aprintf("Record %07d",s.row+1,allocator = ctx.allocator),size = 20),
		app.separator(ctx),
		app.text(ctx,"Monthly activity",color = ctx.theme.colors.muted),
		app.sized(app.custom_canvas(ctx,chart,data),core.grow(),core.fixed(120)),
		app.button(ctx,"Reset workspace",{action = .Reset}),
		app.button(ctx,"Dock" if s.detached else "Detach",Message{action = .Dock if s.detached else .Detach}),
	})
	panel.box.align = .Stretch
	return panel
}

view :: proc(s: Snapshot, ctx: ^Context) -> Widget {
	if s.gallery.active { return gallery_view(s,ctx) }
	selected := new(int,ctx.allocator)
	selected^ = s.row
	query := s.query
	head := app.row(ctx,{
		app.expanded(app.text(ctx,"Records",size = 24)),
		app.badge(ctx,"1,000,000 rows"),
		app.button(ctx,"Components",demo(.Show)),
		app.button(ctx,"Toggle inspector",{action = .Toggle}),
		app.search_commands(ctx, app.button(ctx,"Commands",{action = .Commands},variant = .Primary),
			commands[:2], string(query[:s.length]), proc(q: string) -> Message { return {action = .Query, query = q} },
			s.palette, {action = .Close}),
	}, gap = 12)
	list := app.virtual_list(ctx,1_000_000,32,entry,selected,key = 100)
	panel := inspector(s,ctx)
	body := app.split_pane(ctx,list,panel,s.ratio,proc(v: f32) -> Message { return {action = .Resize, ratio = v} })
	if !s.inspector || s.detached { body = list }
	return app.column(ctx,{head,app.expanded(body),app.text(ctx,"Cmd K   Commands       Cmd I   Inspector       Cmd R   Reset",size = 13)},
		gap = 16,padding = core.inset(20),align = .Stretch)
}

workbench :: proc() -> app.Application(Snapshot,Message,int) {
	return {
		title = "CNC Workbench", window_name = "CNCWorkbench", transparent_titlebar = true, accessibility = true,
		view_menu = true, tray = true,
		panel = {title = "Inspector", view = inspector, detached = proc(s: Snapshot) -> bool { return s.detached }, dock = {action = .Dock}},
		effect = gallery_effect,
		animate = proc(s: Snapshot, clock: app.Clock) -> bool {
			if s.gallery.active { return samples[s.gallery.index].name=="Spinner" }
			return clock.now_ms < 400
		},
		reload_valid = proc(s: Snapshot) -> bool { return s.gallery.index>=0 && s.gallery.index<len(samples) && s.gallery.used>=0 && s.gallery.used<=len(s.gallery.input) && s.gallery.length>=0 && s.gallery.length<=len(s.gallery.search) && s.gallery.choice>=0 && s.gallery.choice<=1 && s.length>=0 && s.length<=len(s.query) && s.ratio>=0.35 && s.ratio<=0.8 },
		initial = {ratio = 0.67, inspector = true}, commands = commands[:], update = update, view = view,
	}
}

main :: proc() {
	spec := workbench()
	gallery_host: Gallery_Host
	spec.user = &gallery_host
	frames: int
	smoke := len(os.args) == 2 && os.args[1] == "--smoke"
	if smoke {
		spec.user = &frames
		spec.window_name = nil
		spec.ready = proc(_: rawptr, host: ^ui.Surface, _: ^state.Actor(Snapshot,Message,int)) {
			_ = ui.schedule_surface_timer(host, 750*time.Millisecond, proc(host: ^ui.Surface, _: rawptr) {
				ui.close_surface(host)
			})
		}
		spec.inspect_frame = proc(user: rawptr, profile: app.Frame_Profile, _: []app.Semantic_Node) {
			if profile.controls > 0 { (cast(^int)user)^ += 1 }
		}
	}
	if !app.run(spec) || (smoke && frames == 0) { os.exit(1) }
	if smoke { fmt.println("Workbench frames",frames) }
}
