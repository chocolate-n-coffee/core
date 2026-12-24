package main

import "core:fmt"
import app "cnc:cnc_app"
import charts "cnc:charts"
import core "cnc:cnc_core"

Snapshot :: struct {
	count: int,
	label: [256]byte,
	length: int,
	checked: bool,
}
Message :: struct {
	action: enum { Increment, Reset, Rename, Toggle },
	text: string,
}

update :: proc(before: Snapshot, message: Message) -> (Snapshot, Maybe(int)) {
	s := before
	switch message.action {
	case .Increment: s.count += 1
	case .Reset: s = {}
	case .Toggle: s.checked = !s.checked
	case .Rename:
		if len(message.text) <= len(s.label) {
			s.length = copy(s.label[:], transmute([]byte)message.text)
		}
	}
	return s, nil
}

view :: proc(s: Snapshot, ctx: ^app.Build_Context(Message)) -> app.Widget(Message) {
	data := s.label
	label := string(data[:s.length]) if s.length > 0 else "Count"
	title := fmt.aprintf("%s: %d", label, s.count, allocator = ctx.allocator)
	return app.column(ctx, {
		app.text(ctx, title, size = 24),
		app.text_field(ctx, string(data[:s.length]), proc(value: string) -> Message {
			return {.Rename, value}
		}, "Counter label", key = 1),
		app.button(ctx, "Increment", {.Increment, ""}, key = 2),
		app.button(ctx, "Reset", {.Reset, ""}, key = 3),
		app.checkbox(ctx, "Show preview", s.checked, {.Toggle, ""}, key = 4),
		preview(s, ctx, title),
	}, gap = 12, padding = core.inset(24), align = .Stretch)
}

preview :: proc(s: Snapshot, ctx: ^app.Build_Context(Message), title: string) -> app.Widget(Message) {
	if !s.checked { return {} }
	data := s.label
	editor := app.text_field(ctx, string(data[:s.length]), proc(value: string) -> Message {
		return {.Rename, value}
	}, "Preview label", key = 5)
	card := app.card(ctx, {
		app.text(ctx, title),
		charts.meter(ctx, f32(s.count)/10, title),
		app.button(ctx, "Add one", {.Increment, ""}),
		app.on_surface(editor, .Native),
	})
	card.label = title
	card.box.align = .Stretch
	return app.on_surface(card, .Canvas)
}

main :: proc() {
	ok := app.run(app.Application(Snapshot, Message, int){
		title = "CNC Counter", width = 480, height = 520, mode = .Light,
		update = update, view = view,
	})
	if !ok { panic("Could not start CNC") }
}
