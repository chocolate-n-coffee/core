package main

import app "cnc:cnc_app"
import "cnc:blocks/headers"

State :: struct {
	section: int,
	panel: bool,
	query: [160]byte,
	length: int,
}
Message :: struct {
	action: enum { Back, Next, Search, Panel },
	text: string,
}

update :: proc(s: State, m: Message) -> (State, Maybe(int)) {
	next := s
	switch m.action {
	case .Back: next.section = 0
	case .Next: next.section = 1
	case .Panel: next.panel = !s.panel
	case .Search: next.length = copy(next.query[:], transmute([]byte)m.text)
	}
	return next, nil
}

header :: proc(s: State, ctx: ^app.Build_Context(Message)) -> app.Widget(Message) {
	query := s.query
	search := app.text_field(ctx, string(query[:s.length]),
		proc(q: string) -> Message { return {action=.Search, text=q} }, "Search", key=1)
	return headers.workspace(ctx, {
		app.button(ctx, "Back", {action=.Back}, variant=.Ghost),
		app.button(ctx, "Next", {action=.Next}, variant=.Ghost),
		search,
	}, app.text(ctx, "Workspace / Notes" if s.section == 0 else "Workspace / Files"), {
		app.button(ctx, "Panel", {action=.Panel}, variant=.Outline, selected=s.panel),
	})
}

view :: proc(s: State, ctx: ^app.Build_Context(Message)) -> app.Widget(Message) {
	query := s.query
	return app.padding(ctx, 16, app.column(ctx, {
		app.text(ctx, "Notes" if s.section == 0 else "Files", size=24),
		app.text(ctx, string(query[:s.length])),
		app.text(ctx, "Panel open" if s.panel else "Panel closed"),
	}, ctx.theme.space.md))
}

main :: proc() {
	if !app.run(app.Application(State, Message, int){
		title="CNC Workspace", width=900, height=540, minimum={480, 240},
		view=view, update=update, unified_titlebar=header,
	}) { panic("Could not open workspace") }
}
