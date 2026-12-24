package main

import "base:runtime"
import app "cnc:cnc_app"
import browser "cnc:platform/web"

Config :: struct {
	calendar, disabled: bool,
	label: string,
	variant: int,
	month, selected: app.Date,
}

config: Config

Event :: struct {
	kind: enum { Press, Navigate, Select },
	date: app.Date,
}

// One WASM instance per Astro element. The input buffer belongs to the
// browser bridge, so keep a private copy for subsequent draws.
label: [8192]byte

@(export)
initialize :: proc "c" (calendar, disabled, variant, length, year, month, day: int) {
	context = runtime.default_context()
	text := browser.input_text(length)
	n := copy(label[:],transmute([]byte)text)
	date := app.Date{year,month,day}
	config = {calendar!=0, disabled!=0, string(label[:n]), variant, date, date}
}

@(export)
selected_date :: proc "c" () -> int {
	d := config.selected
	return d.year*10000 + d.month*100 + d.day
}

main :: proc() {
	ok := app.run(app.Application(int,Event,int){
		title = "CNC",
		update = proc(count: int,event: Event) -> (int,Maybe(int)) {
			switch event.kind {
			case .Press: return count+1,nil
			case .Navigate: config.month = event.date
			case .Select: config.selected = event.date
			}
			return count,nil
		},
		view = proc(_: int,ctx: ^app.Build_Context(Event)) -> app.Widget(Event) {
			if config.calendar {
				node := app.calendar(ctx,config.month,config.selected,
					proc(date: app.Date) -> Event { return {.Select,date} },
					proc(date: app.Date) -> Event { return {.Navigate,date} })
				node.disabled = config.disabled
				return node
			}
			button := app.button(ctx,config.label,{kind=.Press},disabled=config.disabled)
			switch config.variant {
			case 1: button.variant = .Primary
			case 2: button.variant = .Outline
			case 3: button.variant = .Danger
			case 4: button.variant = .Ghost
			}
			return button
		},
	})
	if !ok { panic("Unable to initialize CNC widget") }
}
