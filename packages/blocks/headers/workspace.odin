package headers

import ui "cnc:components"
import core "cnc:cnc_core"

// Navigation and panel actions keep their natural widths. The breadcrumb
// takes the remaining space and clips before reaching either group.
workspace :: proc(ctx: ^ui.Build_Context($M), leading: []ui.Widget(M),
	breadcrumb: ui.Widget(M), trailing: []ui.Widget(M)) -> ui.Widget(M) {
	gap := ctx.theme.space.sm
	center := ui.sized(breadcrumb, core.grow())
	center.box.clip = true
	left, right := ui.row(ctx, leading, gap), ui.row(ctx, trailing, gap)
	left.box.clip, right.box.clip = true, true
	bar := ui.row(ctx, {left, center, right}, gap)
	bar.box.padding = {gap, 0, gap, 0}
	return bar
}
