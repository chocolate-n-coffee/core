#+build !js
package sidebars

import "core:testing"
import ui "cnc:components"

@(test)
search_keeps_original_actions_and_details :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	ctx := ui.Build_Context(int){allocator=context.temp_allocator}
	items := [?]ui.Choice(int){{label="Inbox", message=1}, {label="Archive", key=42, message=7, selected=true}}
	details := [?]ui.Sidebar_Detail{{group="Mail"}, {group="History"}}
	search := proc(q: string) -> int { return len(q) }
	view := searchable(&ctx, items[:], "aRc", search, 90, 91,
		leading=ui.button(&ctx, "Back", 3), details=details[:])
	header, title, list := view.children[0], view.children[1], view.children[2]
	testing.expect_value(t, header.children[0].label, "Back")
	testing.expect_value(t, header.children[1].on_text("abc"), 3)
	testing.expect_value(t, title.label, "1 OF 2")
	rows := list.children[0].children
	testing.expect_value(t, len(rows), 2)
	testing.expect_value(t, rows[0].label, "History")
	testing.expect(t, rows[1].selected && rows[1].key == 42 && rows[1].on_press == 7)
	queries := [?]string{"missing", ""}
	for query, i in queries {
		result := searchable(&ctx, items[:], query, search, 90, 91)
		testing.expect_value(t, len(result.children[2].children[0].children), i*2)
	}
}
