package cnc_ui

import core "cnc:cnc_core"

Rect :: core.Rect
Preset :: core.Preset
View :: core.View
Drawer :: core.Drawer

Layout :: struct {
	top, status: Rect,
	views: [View]Rect,
	navigation_inline, inspector_inline: bool,
	drawer: Drawer,
}

MIN_WIDTH       :: 432
MIN_HEIGHT      :: 300
TOP_HEIGHT      :: 52
STATUS_HEIGHT   :: 30
NAV_WIDTH       :: core.DEFAULT_SCAFFOLD.nav_width
INSPECTOR_WIDTH :: core.DEFAULT_SCAFFOLD.inspector_width
CONTENT_MIN     :: core.DEFAULT_SCAFFOLD.content_min
contains        :: core.contains

// Sizes and positions are in logical UI units. A drawer overlays the content
// without taking space away from it or changing the user's preset.
compute_layout :: proc(width, height: f32, preset: Preset, drawer := Drawer.None) -> Layout {
	layout := core.arrange_scaffold({0, 0, width, height},
		{{.Top, .Navigation, .Inspector, .Status}, preset, drawer, core.DEFAULT_SCAFFOLD})
	return {layout.top, layout.status, layout.views,
		!(.Navigation in layout.available), !(.Inspector in layout.available), layout.drawer}
}
