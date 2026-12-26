package layout

Sidebar_Options :: struct {
	width, collapsed_width: f32,
	collapsible, resizable: Maybe(bool),
}

Sidebar_State :: struct {
	hidden, collapsed: bool,
	width: f32,
}

Sidebar_Layout :: struct {
	expanded, width, maximum: f32,
	drawer, collapsed, collapsible, resizable: bool,
}

// The breakpoint follows the preferred expanded width. Collapsing a rail
// must not change a drawer into an inline panel or erase the user's width.
sidebar_layout :: proc(state: Sidebar_State, options: Sidebar_Options, viewport, content_min: f32) -> Sidebar_Layout {
	normal := options.width if options.width > 0 else 240
	expanded := max(160, state.width if state.width > 0 else normal)
	rail := clamp(options.collapsed_width if options.collapsed_width > 0 else 56, 44, expanded)
	maximum := max(0, viewport - content_min)
	drawer := maximum < expanded
	can_collapse := (options.collapsible.? or_else true) && !drawer
	collapsed := can_collapse && state.collapsed
	width := rail if collapsed else expanded
	if state.hidden && !drawer { width = 0 }
	return {expanded, width, maximum, drawer, collapsed, can_collapse,
		(options.resizable.? or_else true) && !drawer && !collapsed && !state.hidden}
}
