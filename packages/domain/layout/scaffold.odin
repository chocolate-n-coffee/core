package layout

Rect :: struct { x, y, w, h: f32 }
Size :: struct { w, h: f32 }

contains :: proc(r: Rect, x, y: f32) -> bool {
	return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
}

intersect :: proc(a, b: Rect) -> Rect {
	x, y := max(a.x, b.x), max(a.y, b.y)
	return {x, y, max(0, min(a.x + a.w, b.x + b.w) - x), max(0, min(a.y + a.h, b.y + b.h) - y)}
}

Preset :: enum { Full_Bars, Sidebar_To_Top, Full_Sidebar }
View :: enum { Navigation, Content, Inspector }
Drawer :: enum { None, Navigation, Inspector }
Slot :: enum { Top, Navigation, Inspector, Status }
Slots :: bit_set[Slot]

Scaffold_Metrics :: struct {
	top_height, status_height, nav_width, inspector_width, content_min: f32,
}

DEFAULT_SCAFFOLD :: Scaffold_Metrics{52, 30, 212, 244, 448}

Scaffold :: struct {
	slots: Slots,
	preset: Preset,
	drawer: Drawer,
	metrics: Scaffold_Metrics,
}

Scaffold_Layout :: struct {
	top, status: Rect,
	views: [View]Rect,
	available: bit_set[Drawer],
	drawer: Drawer,
}

drawer_view :: proc(drawer: Drawer) -> View {
	return .Navigation if drawer == .Navigation else .Inspector
}

// Slots describe the contents supplied by the app. All coordinates, including
// nonzero origins for embedded previews, are in logical units.
arrange_scaffold :: proc(viewport: Rect, spec: Scaffold) -> Scaffold_Layout {
	slots, preset, open, metrics := spec.slots, spec.preset, spec.drawer, spec.metrics
	x, y := viewport.x, viewport.y
	w, h := max(viewport.w, 0), max(viewport.h, 0)
	top_h := clamp(metrics.top_height, 0, h) if .Top in slots else 0
	bottom_h := clamp(metrics.status_height, 0, h - top_h) if .Status in slots else 0
	body_h := h - top_h - bottom_h
	nav_width, detail_width := max(metrics.nav_width, 0), max(metrics.inspector_width, 0)
	content_min := max(metrics.content_min, 0)
	nav_inline := .Navigation in slots && w >= nav_width + content_min
	nav_w := nav_width if nav_inline else 0
	detail_inline := .Inspector in slots && w >= nav_w + detail_width + content_min
	detail_w := detail_width if detail_inline else 0
	top_inset := 0 if preset == .Full_Bars else nav_w
	bottom_inset := nav_w if preset == .Full_Sidebar else 0

	layout := Scaffold_Layout{
		top = {x + top_inset, y, w - top_inset, top_h},
		status = {x + bottom_inset, y + h - bottom_h, w - bottom_inset, bottom_h},
	}
	layout.views[.Content] = {x + nav_w, y + top_h, w - nav_w - detail_w, body_h}
	if nav_inline {
		start := top_h if preset == .Full_Bars else 0
		end := h if preset == .Full_Sidebar else h - bottom_h
		layout.views[.Navigation] = {x, y + start, nav_w, end - start}
	} else if .Navigation in slots && nav_width > 0 {
		layout.available += {.Navigation}
	}
	if detail_inline {
		layout.views[.Inspector] = {x + w - detail_w, y + top_h, detail_w, body_h}
	} else if .Inspector in slots && detail_width > 0 {
		layout.available += {.Inspector}
	}
	if open in layout.available {
		layout.drawer = open
		switch open {
		case .Navigation: layout.views[.Navigation] = {x, y + top_h, min(w, nav_width), body_h}
		case .Inspector:
			width := min(w - nav_w, detail_width)
			layout.views[.Inspector] = {x + w - width, y + top_h, width, body_h}
		case .None:
		}
	}
	return layout
}
