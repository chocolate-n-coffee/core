package application

import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

collapsible :: proc(ctx: ^Build_Context($M), summary, details: Widget(M), open: bool) -> Widget(M) {
	return column(ctx, {summary, details if open else Widget(M){}}, gap = ctx.theme.space.xs, align = .Stretch)
}

Disclosure :: struct($M: typeid) { label: string, key: core.ID, open: bool, toggle: M, body: Widget(M) }

accordion :: proc(ctx: ^Build_Context($M), disclosures: []Disclosure(M)) -> Widget(M) {
	items := make([]Widget(M), len(disclosures), ctx.allocator)
	for entry, i in disclosures {
		trigger := button(ctx, entry.label, entry.toggle, selected = entry.open, variant = .Outline)
		items[i] = collapsible(ctx, trigger, entry.body, entry.open)
		items[i].key = entry.key
	}
	return column(ctx, items, gap = ctx.theme.space.xs, align = .Stretch)
}

toggle_group :: proc(ctx: ^Build_Context($M), options: []Choice(M)) -> Widget(M) {
	items := make([]Widget(M), len(options), ctx.allocator)
	for option, i in options {
		items[i] = button(ctx, option.label, option.message, option.key, .Outline, option.selected, option.disabled)
	}
	return row(ctx, items, ctx.theme.space.xs)
}

pagination :: proc(ctx: ^Build_Context($M), page_label: string, previous, next: M,
	has_previous, has_next: bool) -> Widget(M) {
	return row(ctx, {button(ctx, "Previous", previous, disabled = !has_previous),
		text(ctx, page_label), button(ctx, "Next", next, disabled = !has_next)}, gap = ctx.theme.space.sm)
}

Breadcrumb :: struct($M: typeid) { label: string, navigate: Maybe(M) }

breadcrumb :: proc(ctx: ^Build_Context($M), path: []Breadcrumb(M)) -> Widget(M) {
	items := make([]Widget(M), max(0, len(path) * 2 - 1), ctx.allocator)
	for segment, i in path {
		if i > 0 { items[i * 2 - 1] = text(ctx, "/", color = ctx.theme.colors.muted) }
		if action, linked := segment.navigate.?; linked {
			items[i * 2] = button(ctx, segment.label, action, variant = .Ghost)
		} else { items[i * 2] = text(ctx, segment.label) }
	}
	return row(ctx, items, gap = ctx.theme.space.xs)
}

field :: proc(ctx: ^Build_Context($M), label: string, control: Widget(M), hint := "", invalid := false) -> Widget(M) {
	label := text(ctx, label)
	colors := ctx.theme.colors
	help := text(ctx, hint, ctx.theme.text.caption, wrap = true, color = colors.danger if invalid else colors.muted)
	if hint == "" { return column(ctx, {label, control}, gap = ctx.theme.space.xs, align = .Stretch) }
	return column(ctx, {label, control, help}, gap = ctx.theme.space.xs, align = .Stretch)
}

Tone :: enum { Neutral, Success, Warning, Error }

alert :: proc(ctx: ^Build_Context($M), title, body: string, tone: Tone = .Neutral) -> Widget(M) {
	p := ctx.theme.colors
	ink := [Tone]theme.Color{.Neutral = p.ink, .Success = p.success, .Warning = p.warning, .Error = p.danger}
	return card(ctx, {text(ctx, title, ctx.theme.text.heading, wrap = true, color = ink[tone]), text(ctx, body, wrap = true)})
}

skeleton :: proc(ctx: ^Build_Context($M), width, height: f32) -> Widget(M) {
	return {kind = .Container, box = {width = core.fixed(width), height = core.fixed(height)},
		background = ctx.theme.colors.hover}
}
