package cnc_style

import core "cnc:cnc_core"
import ui "cnc:cnc_ui"

Palette :: struct {
	surface, sidebar, work_area, border, accent, ink, muted, shade, focus: ui.Color,
}

Visual_State :: struct { hovered, pressed, focused, selected, disabled: bool }
Style_Painter :: #type proc(canvas: ^ui.Canvas, control: core.Control, state: Visual_State, style: ^Style)

Style :: struct {
	metrics: core.Style_Metrics,
	palette: Palette,
	painter: Style_Painter,
}

DEFAULT :: Style{
	metrics = core.DEFAULT_METRICS,
	palette = {
		surface = ui.SURFACE, sidebar = ui.SIDEBAR, work_area = ui.WORK_AREA,
		border = ui.BORDER, accent = ui.ACCENT, ink = ui.INK, muted = ui.MUTED,
		shade = {20, 37, 28, 86}, focus = {38, 104, 82, 255},
	},
}

measure :: proc(user: rawptr, label: string, size: f32, face: core.Typeface) -> core.Size {
	canvas := cast(^ui.Canvas)user
	return {ui.text_width(canvas, label, size, face), ui.line_height(canvas, size, face)}
}

text_measurer :: proc(canvas: ^ui.Canvas) -> core.Text_Measurer {
	return {measure, canvas}
}

paint_control :: proc(canvas: ^ui.Canvas, control: core.Control, interaction: core.Interaction, style: ^Style) {
	if control.clip.w <= 0 || control.clip.h <= 0 { return }
	state := Visual_State{
		hovered = interaction.hovered == control.id,
		pressed = interaction.pressed == control.id,
		focused = interaction.focused == control.id,
		selected = control.selected,
		disabled = control.disabled,
	}
	ui.set_clip(canvas, control.clip)
	defer ui.clear_clip(canvas)
	if style.painter != nil {
		style.painter(canvas, control, state, style)
	} else {
		default_painter(canvas, control, state, style)
	}
}

default_painter :: proc(canvas: ^ui.Canvas, control: core.Control, state: Visual_State, style: ^Style) {
	r := control.bounds
	p := style.palette
	fill := p.surface
	if state.selected || state.hovered { fill = p.accent }
	if state.pressed { fill = p.border }
	if state.disabled { fill = p.work_area }
	ui.fill(canvas, r, fill)
	if control.role == .Button && control.zone != .Navigation {
		ui.stroke_rect(canvas, r, 1, p.border)
	}
	if control.role == .Tab && state.selected {
		ui.fill(canvas, {r.x, r.y + r.h - 2, r.w, 2}, p.focus)
	}
	paint_label(canvas, control, state, style)
	if state.focused { ui.stroke_rect(canvas, {r.x + 1, r.y + 1, r.w - 2, r.h - 2}, 1, p.focus) }
}

paint_label :: proc(canvas: ^ui.Canvas, control: core.Control, state: Visual_State, style: ^Style) {
	r := control.bounds
	size, pad := style.metrics.button.font_size, style.metrics.button.padding_x
	if control.role == .Tab { size, pad = style.metrics.tab.font_size, style.metrics.tab.padding_x }
	w := ui.text_width(canvas, control.label, size)
	available := max(0, r.w - 2 * pad)
	offset := max(0, (available - w) / 2)
	if control.zone == .Navigation { offset = 0 }
	y := r.y + (r.h - ui.line_height(canvas, size)) / 2
	color := style.palette.muted if state.disabled else style.palette.ink
	ui.text(canvas, control.label, r.x + pad + offset, y, size, color, available - offset)
}
