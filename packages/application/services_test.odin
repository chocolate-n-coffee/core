#+build !js
package application

import "core:strings"
import "core:testing"
import core "cnc:cnc_core"

@(test)
cut_requires_a_successful_write_and_paste_uses_the_host :: proc(t: ^testing.T) {
	field: Field_State
	defer core.text_edit_destroy(&field.edit)
	testing.expect(t, core.text_edit_init(&field.edit, "Café") == nil)
	core.text_edit_set_selection(&field.edit, 2, 5)
	node := View_Node(int){edit = &field}
	services := Services{
		write_clipboard = proc(_: ^Services, _: string) -> bool { return false },
		read_clipboard = proc(_: ^Services) -> (string, bool) { return strings.clone("ke"), true },
	}
	cut := core.Native_Event{key = .X, modifiers = {.Control}}
	changed, handled := field_key(&node, cut, &services)
	testing.expect(t, handled && !changed && core.text_edit_selected_text(&field.edit) == "fé")
	services.write_clipboard = proc(_: ^Services, value: string) -> bool { return value == "fé" }
	changed, handled = field_key(&node, cut, &services)
	testing.expect(t, handled && changed && core.text_edit_text(&field.edit) == "Ca")
	changed, handled = field_key(&node, {key = .V, modifiers = {.Super}}, &services)
	testing.expect(t, handled && changed && core.text_edit_text(&field.edit) == "Cake")
}
