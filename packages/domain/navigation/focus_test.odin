#+build !js
package navigation

import "core:testing"
import geometry "../layout"
import widgets "../interaction"

@(test)
modal_owns_focus_and_blocks_shell_shortcuts :: proc(t: ^testing.T) {
	nav := Navigation{scene = {interaction = {focused = 7, pressed = 7}}}
	shell: geometry.Scaffold_Layout
	controls := [?]widgets.Control{widgets.button(1, "Cancel", {0, 0, 40, 30}, true),
		widgets.button(2, "OK", {40, 0, 40, 30})}
	sync_focus(&nav, controls[:], true, true, &shell)
	testing.expect_value(t, nav.scene.interaction, widgets.Interaction{focused = 2})
	changed, activated := dispatch(&nav, controls[:], true, &shell, {kind = .Key, key = .Three})
	testing.expect(t, !changed && activated == nil)
	_, activated = dispatch(&nav, controls[:], true, &shell, {kind = .Key, key = .Enter})
	testing.expect_value(t, activated, Maybe(Control_Activated)(Control_Activated{2}))
	controls[1].disabled = true
	sync_focus(&nav, controls[:], true, true, &shell)
	testing.expect_value(t, nav.scene.interaction.focused, 0)
	controls[0] = widgets.button(7, "Open", {0, 0, 40, 30})
	sync_focus(&nav, controls[:], false, false, &shell)
	testing.expect_value(t, nav.scene.interaction.focused, 7)
	testing.expect_value(t, nav.return_focus, 0)
}
