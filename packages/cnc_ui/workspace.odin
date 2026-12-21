package cnc_ui

import "core:fmt"
import "core:math"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

App :: struct {
	title: cstring,
	status: string,
	initial_preset: Preset,
	theme: ^Theme,
	secondary_font: []byte,
	user: rawptr,
	// Return the full scrollable height for this view at the given width.
	measure: proc(canvas: ^Canvas, view: View, width: f32, user: rawptr) -> f32,
	// Bounds begin at the scrolled content origin. The view is clipped to its viewport.
	draw: proc(canvas: ^Canvas, view: View, bounds: Rect, user: rawptr),
	// Coordinates are local to the scrollable content. Return true to reset the content scroll.
	click: proc(view: View, x, y: f32, user: rawptr) -> bool,
}

INK       :: Color{29, 43, 39, 255}
MUTED     :: Color{76, 95, 87, 255}
SURFACE   :: Color{252, 252, 249, 255}
SIDEBAR   :: Color{236, 241, 234, 255}
WORK_AREA :: Color{241, 244, 240, 255}
BORDER    :: Color{218, 226, 219, 255}
ACCENT    :: Color{204, 228, 213, 255}

Theme :: struct {
	surface, sidebar, work_area, border, accent, ink, muted, shade: Color,
}

DEFAULT_THEME :: Theme{
	surface = SURFACE, sidebar = SIDEBAR, work_area = WORK_AREA,
	border = BORDER, accent = ACCENT, ink = INK, muted = MUTED, shade = {20, 37, 28, 86},
}

PRESET_NAMES := [Preset]string{
	.Full_Bars = "Full bars",
	.Sidebar_To_Top = "Sidebar top",
	.Full_Sidebar = "Full sidebar",
}
DRAWER_VIEW := [Drawer]View{.None = .Content, .Navigation = .Navigation, .Inspector = .Inspector}

Workspace :: struct {
	app: App,
	theme: Theme,
	canvas: ^Canvas,
	preset: Preset,
	drawer: Drawer,
	layout: Layout,
	scroll: [View]f32,
	limits: [View]f32,
	preset_buttons: [Preset]Rect,
	drawer_buttons: [Drawer]Rect,
}

run :: proc(app: App) -> bool {
	workspace := Workspace{app = app, theme = DEFAULT_THEME, preset = app.initial_preset}
	if app.theme != nil { workspace.theme = app.theme^ }
	return run_surface({
		title = app.title, secondary_font = app.secondary_font,
		gpu = true, user = &workspace,
		frame = proc(user: rawptr, canvas: ^Canvas, viewport: Rect) {
			state := cast(^Workspace)user
			state.canvas = canvas
			redraw(state, viewport)
		},
		input = proc(user: rawptr, input: core.Input) -> bool {
			state := cast(^Workspace)user
			#partial switch input.kind {
			case .Up: return handle_click(state, input.x, input.y)
			case .Wheel:
				if view, hit := view_at(state.layout, input.x, input.y); hit {
					state.scroll[view] += input.wheel
					return true
				}
			case .Key: return handle_key(state, input.key)
			}
			return false
		},
	})
}

sdl_error :: proc(action: string) -> bool {
	fmt.eprintf("cnc: %s: %s\n", action, sdl.GetError())
	return false
}

handle_key :: proc(state: ^Workspace, key: core.Key) -> bool {
	#partial switch key {
	case .One: state.preset = .Full_Bars
	case .Two: state.preset = .Sidebar_To_Top
	case .Three: state.preset = .Full_Sidebar
	case .Escape:
		if state.drawer == .None { return false }
		state.drawer = .None
	case .Home, .End, .Page_Up, .Page_Down:
		view := DRAWER_VIEW[state.drawer]
		page := max(0, state.layout.views[view].h - 24)
		#partial switch key {
		case .Home: state.scroll[view] = 0
		case .End: state.scroll[view] = state.limits[view]
		case .Page_Up: state.scroll[view] -= page
		case .Page_Down: state.scroll[view] += page
		}
	case: return false
	}
	return true
}

handle_click :: proc(state: ^Workspace, x, y: f32) -> bool {
	for rect, preset in state.preset_buttons {
		if contains(rect, x, y) {
			state.preset = preset
			return true
		}
	}
	for drawer in ([2]Drawer{.Navigation, .Inspector}) {
		if contains(state.drawer_buttons[drawer], x, y) {
			state.drawer = .None if state.drawer == drawer else drawer
			return true
		}
	}
	view, hit := view_at(state.layout, x, y)
	if !hit {
		if state.drawer == .None { return false }
		state.drawer = .None
		return true
	}
	if state.app.click == nil { return false }
	rect := state.layout.views[view]
	if state.app.click(view, x - rect.x, y - rect.y + state.scroll[view], state.app.user) {
		state.scroll[.Content] = 0
		if view == .Navigation { state.drawer = .None }
	}
	return true
}

view_at :: proc(layout: Layout, x, y: f32) -> (View, bool) {
	if layout.drawer != .None {
		view := DRAWER_VIEW[layout.drawer]
		return view, contains(layout.views[view], x, y)
	}
	for rect, view in layout.views {
		if contains(rect, x, y) { return view, true }
	}
	return .Content, false
}

redraw :: proc(state: ^Workspace, viewport: Rect) {
	canvas := state.canvas
	theme := state.theme
	state.layout = compute_layout(viewport.w, viewport.h, state.preset, state.drawer)
	state.drawer = state.layout.drawer

	fill(canvas, viewport, theme.surface)
	for view in ([3]View{.Content, .Navigation, .Inspector}) {
		if state.drawer != .None && view == DRAWER_VIEW[state.drawer] { continue }
		draw_view(state, view)
	}
	if state.drawer != .None {
		fill(canvas, state.layout.views[.Content], theme.shade)
		draw_view(state, DRAWER_VIEW[state.drawer])
	}
	draw_toolbar(state)
	status := state.layout.status
	fill(canvas, status, theme.surface)
	fill(canvas, {status.x, status.y, status.w, 1}, theme.border)
	text(canvas, state.app.status, status.x + 16, status.y + 8, 13, theme.muted, status.w - 32)
}

draw_view :: proc(state: ^Workspace, view: View) {
	canvas := state.canvas
	rect := state.layout.views[view]
	if rect.w <= 0 || rect.h <= 0 { return }

	theme := state.theme
	background := theme.surface
	switch view {
	case .Content: background = theme.work_area
	case .Navigation: background = theme.sidebar
	case .Inspector:
	}
	fill(canvas, rect, background)
	height := rect.h
	if state.app.measure != nil {
		height = max(height, state.app.measure(canvas, view, rect.w, state.app.user))
	}
	state.limits[view] = height - rect.h
	state.scroll[view] = clamp(state.scroll[view], 0, state.limits[view])

	set_clip(canvas, rect)
	if state.app.draw != nil {
		bounds := Rect{rect.x, rect.y - state.scroll[view], rect.w, height}
		state.app.draw(canvas, view, bounds, state.app.user)
	}
	if height > rect.h {
		thumb := min(rect.h, max(24, rect.h * rect.h / height))
		y := rect.y + (rect.h - thumb) * state.scroll[view] / state.limits[view]
		thumb_color := theme.muted
		thumb_color.a = 100
		fill(canvas, {rect.x + rect.w - 6, y, 3, thumb}, thumb_color)
	}
	clear_clip(canvas)
	switch view {
	case .Navigation: fill(canvas, {rect.x + rect.w - 1, rect.y, 1, rect.h}, theme.border)
	case .Inspector: fill(canvas, {rect.x, rect.y, 1, rect.h}, theme.border)
	case .Content:
	}
}

draw_toolbar :: proc(state: ^Workspace) {
	top := state.layout.top
	canvas := state.canvas
	theme := state.theme
	fill(canvas, top, theme.surface)
	fill(canvas, {top.x, top.y + top.h - 1, top.w, 1}, theme.border)
	set_clip(canvas, top)
	defer clear_clip(canvas)

	x := top.x + top.w - 12
	y := top.y + (top.h - 30) / 2
	state.drawer_buttons = {}
	if !state.layout.inspector_inline {
		x -= 60
		state.drawer_buttons[.Inspector] = {x, y, 60, 30}
		draw_button(canvas, state.drawer_buttons[.Inspector], "Details", state.drawer == .Inspector, theme)
		x -= 5
	}
	if !state.layout.navigation_inline {
		x -= 44
		state.drawer_buttons[.Navigation] = {x, y, 44, 30}
		draw_button(canvas, state.drawer_buttons[.Navigation], "Nav", state.drawer == .Navigation, theme)
		x -= 5
	}
	x -= 5
	for preset in ([3]Preset{.Full_Sidebar, .Sidebar_To_Top, .Full_Bars}) {
		label := PRESET_NAMES[preset]
		width := math.ceil(text_width(canvas, label, 14)) + 18
		x -= width
		rect := Rect{x, y, width, 30}
		state.preset_buttons[preset] = rect
		draw_button(canvas, rect, label, state.preset == preset, theme)
		x -= 4
	}
	text(canvas, string(state.app.title), top.x + 16, top.y + (top.h - 18) / 2,
		18, theme.ink, x - top.x - 26)
}

draw_button :: proc(canvas: ^Canvas, rect: Rect, label: string, active: bool, theme: Theme) {
	fill(canvas, rect, theme.border)
	fill(canvas, {rect.x + 1, rect.y + 1, rect.w - 2, rect.h - 2}, theme.accent if active else theme.surface)
	text(canvas, label, rect.x + 9, rect.y + 8, 14, theme.ink)
}
