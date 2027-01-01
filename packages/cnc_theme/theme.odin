package cnc_theme

import core "cnc:cnc_core"

Color :: struct { r, g, b, a: u8 }
Palette :: struct {
	canvas, surface, sidebar, elevated, border, shade: Color,
	ink, muted, focus, hover, pressed, selection: Color,
	accent, on_accent, danger, on_danger, success, warning: Color,
}
Spacing :: struct { xs, sm, md, lg, xl: f32 }
Radii :: struct { sm, md, lg, pill: f32 }
Typography :: struct { caption, body, heading, title: f32 }
Corner_Style :: enum { Circular, Continuous }
Mode :: enum { System, Light, Dark }
Variant :: enum { Default, Primary, Ghost, Danger, Outline }
Visual :: struct { hovered, pressed, focused, selected, disabled, focus_visible: bool }
Appearance :: struct { fill, ink, border, focus: Color, radius: f32 }
Painter :: #type proc(theme: ^Theme, variant: Variant, visual: Visual) -> Appearance

Component_Metrics :: struct {
	icon, avatar, popup, sheet, dialog, property_label: f32,
}
DEFAULT_COMPONENTS :: Component_Metrics{20, 36, 220, 300, 420, 120}

Text_Style :: struct {
	size, line_height: f32,
	weight: int,
	face: core.Typeface,
}
Text_Role :: enum { Navigation, Metadata, Message, Heading, Code }

Panel_Style :: struct {
	fill, border, shadow: Color,
	radius, border_width, elevation: f32,
	clip: bool,
}

Theme :: struct {
	corners: Corner_Style,
	panel: Maybe(Panel_Style),
	styles: [Text_Role]Text_Style,
	components: Component_Metrics,
	colors: Palette,
	space: Spacing,
	radius: Radii,
	text: Typography,
	metrics: core.Style_Metrics,
	painter: Painter,
}

LIGHT :: Theme{
	components = DEFAULT_COMPONENTS,
	colors = {
		canvas = {239, 241, 245, 255}, surface = {255, 255, 255, 255}, sidebar = {246, 247, 250, 255},
		elevated = {255, 255, 255, 255}, border = {208, 214, 223, 255}, shade = {17, 24, 39, 102},
		ink = {24, 32, 46, 255}, muted = {82, 96, 116, 255}, focus = {30, 93, 181, 255},
		selection = {188, 215, 252, 255}, hover = {225, 234, 248, 255}, pressed = {206, 220, 243, 255},
		accent = {29, 83, 163, 255}, on_accent = {255, 255, 255, 255},
		danger = {172, 34, 54, 255}, on_danger = {255, 255, 255, 255},
		success = {29, 119, 77, 255}, warning = {153, 93, 14, 255},
	},
	space = {4, 8, 12, 20, 32}, radius = {3, 6, 12, 999}, text = {12, 15, 22, 32},
	metrics = core.DEFAULT_METRICS,
}

DARK :: Theme{
	components = DEFAULT_COMPONENTS,
	colors = {
		canvas = {20, 23, 30, 255}, surface = {28, 33, 42, 255}, sidebar = {23, 27, 35, 255},
		elevated = {37, 44, 56, 255}, border = {69, 80, 98, 255}, shade = {3, 6, 12, 160},
		ink = {238, 241, 247, 255}, muted = {167, 181, 201, 255}, focus = {152, 196, 255, 255},
		selection = {54, 81, 120, 255}, hover = {43, 57, 78, 255}, pressed = {52, 69, 93, 255},
		accent = {146, 189, 251, 255}, on_accent = {12, 34, 68, 255},
		danger = {250, 150, 162, 255}, on_danger = {73, 16, 29, 255},
		success = {102, 209, 153, 255}, warning = {255, 200, 114, 255},
	},
	space = LIGHT.space, radius = LIGHT.radius, text = LIGHT.text, metrics = core.DEFAULT_METRICS,
}

resolve :: proc(mode: Mode, system_dark: bool) -> Theme {
	return DARK if mode == .Dark || (mode == .System && system_dark) else LIGHT
}

appearance :: proc(theme: ^Theme, variant: Variant, visual: Visual) -> Appearance {
	if theme.painter != nil { return theme.painter(theme, variant, visual) }
	return default_appearance(theme, variant, visual)
}

default_appearance :: proc(theme: ^Theme, variant: Variant, visual: Visual) -> Appearance {
	p := theme.colors
	result := Appearance{fill = p.surface, ink = p.ink, radius = theme.radius.md}
	if variant == .Outline || variant == .Default { result.border = p.border }
	if variant == .Ghost { result.fill = {} }
	if visual.hovered || visual.selected { result.fill = p.hover }
	if visual.pressed { result.fill = p.pressed }
	if variant == .Primary { result.fill, result.ink = p.accent, p.on_accent }
	if variant == .Danger { result.fill, result.ink = p.danger, p.on_danger }
	if visual.disabled { result.fill, result.ink = p.canvas, p.muted }
	if visual.focused { result.focus = p.focus }
	return result
}
