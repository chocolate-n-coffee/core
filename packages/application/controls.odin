package application

import "core:strings"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

badge :: proc(ctx: ^Build_Context($M), label: string) -> Widget(M) {
	return {kind = .Badge, label = strings.clone(label, ctx.allocator), font_size = ctx.theme.text.caption}
}

separator :: proc(ctx: ^Build_Context($M)) -> Widget(M) {
	return {kind = .Separator, box = {width = core.grow(), height = core.fixed(1)}}
}

card :: proc(ctx: ^Build_Context($M), children: []Widget(M)) -> Widget(M) {
	node := column(ctx, children, ctx.theme.space.sm, core.inset(ctx.theme.space.md))
	node.kind = .Card
	return node
}

checkbox :: proc(ctx: ^Build_Context($M), label: string, checked: bool, on_change: M,
	key: core.ID = 0, disabled := false) -> Widget(M) {
	node := button(ctx, label, on_change, key, .Ghost, checked, disabled)
	node.kind = .Checkbox
	return node
}

switch_control :: proc(ctx: ^Build_Context($M), label: string, checked: bool, on_change: M,
	key: core.ID = 0, disabled := false) -> Widget(M) {
	node := checkbox(ctx, label, checked, on_change, key, disabled)
	node.kind = .Switch
	return node
}

Choice :: struct($M: typeid) {
	label: string,
	message: M,
	key: core.ID,
	selected, disabled: bool,
	icons: Control_Icons,
}

radio_group :: proc(ctx: ^Build_Context($M), options: []Choice(M), group: core.ID) -> Widget(M) {
	items := make([]Widget(M), len(options), ctx.allocator)
	for item, i in options {
		items[i] = checkbox(ctx, item.label, item.selected, item.message, item.key, item.disabled)
		items[i].kind, items[i].tab_group = .Radio, group
	}
	return column(ctx, items, ctx.theme.space.xs)
}

tabs :: proc(ctx: ^Build_Context($M), options: []Choice(M), group: core.ID) -> Widget(M) {
	items := make([]Widget(M), len(options), ctx.allocator)
	for item, i in options {
		items[i] = tab(ctx, item.label, item.message, group, item.key, item.selected, item.disabled)
	}
	return row(ctx, items, ctx.theme.space.xs)
}

slider :: proc(ctx: ^Build_Context($M), value: f32, on_change: proc(f32) -> M,
	key: core.ID = 0, step: f32 = 0.05, disabled := false) -> Widget(M) {
	return {kind = .Slider, value = clamp(value, 0, 1), on_value = on_change, step = step, key = key,
		disabled = disabled, box = {width = core.grow()}}
}

progress :: proc(ctx: ^Build_Context($M), value: f32) -> Widget(M) {
	return {kind = .Progress, value = clamp(value, 0, 1), box = {width = core.grow()}}
}

// on_change and update receive a borrowed UTF-8 string. Copy it into app-owned
// storage if it will be kept in the application snapshot or an async command.
text_field :: proc(ctx: ^Build_Context($M), value: string, on_change: proc(string) -> M,
	placeholder := "", key: core.ID = 0, disabled := false, multiline := false, loc := #caller_location) -> Widget(M) {
	return {kind = .Text_Field, source = origin(ctx,loc), label = strings.clone(value, ctx.allocator),
		placeholder = strings.clone(placeholder, ctx.allocator), on_text = on_change,
		key = key, multiline = multiline, disabled = disabled, box = {width = core.grow()}}
}

textarea :: proc(ctx: ^Build_Context($M), value: string, on_change: proc(string) -> M,
	placeholder := "", key: core.ID = 0, disabled := false, loc := #caller_location,
	min_rows := 0, max_rows := 7) -> Widget(M) {
	field := text_field(ctx, value, on_change, placeholder, key, disabled, multiline = true, loc = loc)
	field.min_rows, field.max_rows = min_rows, max_rows
	return field
}
