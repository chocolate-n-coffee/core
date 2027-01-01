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

@(test)
focus_modality_survives_dialog :: proc(t: ^testing.T) {
	nav: Navigation
	items := [?]widgets.Control{widgets.button(1,"A",{0,0,40,30}),widgets.button(2,"B",{40,0,40,30})}
	for reverse in ([2]bool{false,true}) {
		_,_ = dispatch(&nav,items[:],false,nil,{kind=.Key,key=.Tab,shift=reverse})
		testing.expect(t,nav.scene.interaction.focus_visible)
		testing.expect_value(t,nav.scene.interaction.focused,widgets.ID(2 if reverse else 1))
	}
	for pointer in ([2]bool{false,true}) {
		if pointer {
			for kind in ([2]widgets.Input_Kind{.Down,.Up}) {
				_,_ = dispatch(&nav,items[:],false,nil,{kind=kind,x=45,y=10})
				testing.expect(t,!nav.scene.interaction.focus_visible)
			}
		}
		sync_focus(&nav,items[:1],true,false,nil)
		sync_focus(&nav,items[:],false,false,nil)
		testing.expect_value(t,nav.scene.interaction.focused,2)
		testing.expect_value(t,nav.scene.interaction.focus_visible,!pointer)
	}
}
