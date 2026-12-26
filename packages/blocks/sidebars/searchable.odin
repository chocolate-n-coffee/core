package sidebars

import "core:fmt"
import "core:strings"
import ui "cnc:components"
import core "cnc:cnc_core"

// The caller owns the query and selection. Details follow the unfiltered entries.
searchable :: proc(ctx: ^ui.Build_Context($M), entries: []ui.Choice(M), query: string,
	on_search: proc(string) -> M, search_key, list_key: core.ID, placeholder := "Search",
	leading: Maybe(ui.Widget(M)) = nil, options: ui.Sidebar_Options = {},
	details: []ui.Sidebar_Detail = nil) -> ui.Widget(M) {
	visible := entries
	metadata := details
	if query != "" {
		filter := strings.to_lower(query, ctx.allocator)
		visible = make([]ui.Choice(M), len(entries), ctx.allocator)
		metadata = make([]ui.Sidebar_Detail, min(len(entries), len(details)), ctx.allocator)
		count := 0
		for entry, i in entries {
			if !strings.contains(strings.to_lower(entry.label, ctx.allocator), filter) { continue }
			visible[count] = entry
			if i < len(details) { metadata[count] = details[i] }
			count += 1
		}
		visible = visible[:count]
		metadata = metadata[:min(count, len(metadata))]
	}
	field := ui.text_field(ctx, query, on_search, placeholder, search_key)
	header := field
	if action, ok := leading.?; ok {
		header = ui.column(ctx, {action, field}, ctx.theme.space.sm, align=.Stretch)
	}
	title := fmt.aprintf("%d OF %d", len(visible), len(entries), allocator=ctx.allocator)
	return ui.sidebar(ctx, title, visible, list_key, options, header, metadata)
}
