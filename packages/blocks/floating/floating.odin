package floating

import "core:strings"
import ui "cnc:components"
import core "cnc:cnc_core"

sidebar :: proc(ctx: ^ui.Build_Context($M), title: string, entries: []ui.Choice(M), key: core.ID,
	options: ui.Sidebar_Options = {}, header: Maybe(ui.Widget(M)) = nil,
	details: []ui.Sidebar_Detail = nil) -> ui.Widget(M) {
	return ui.glass(ctx, ui.sidebar(ctx, title, entries, key, options, header, details))
}

toolbar :: proc(ctx: ^ui.Build_Context($M), actions: []ui.Widget(M)) -> ui.Widget(M) {
	return ui.glass(ctx, ui.toolbar(ctx, actions))
}

composer :: proc(ctx: ^ui.Build_Context($M), draft: string, change: proc(string) -> M,
	send: M, key: core.ID, placeholder := "Write a message") -> ui.Widget(M) {
	field := ui.textarea(ctx, draft, change, placeholder, key)
	lines := clamp(1 + strings.count(draft, "\n"), 1, 5)
	field.box.height = core.fixed(16 + f32(lines)*22)
	action := ui.button(ctx, "Send", send, variant=.Primary, disabled=strings.trim_space(draft) == "")
	return toolbar(ctx, {field, action})
}
