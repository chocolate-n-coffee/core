package navigation

import geometry "../layout"
import widgets "../interaction"

// One focus history per window. A modal temporarily owns interaction while
// the underlying scene keeps its drawer, scroll positions and focus zone.
Navigation :: struct {
	scene: Scene_State,
	modal_open: bool,
	return_focus: widgets.ID,
	return_visible: bool,
}

Control_Activated :: struct { id: widgets.ID }

// Reconcile after layout, before routing the next input. Controls are borrowed
// from the current frame and already restricted to the active modal, if any.
sync_focus :: proc(nav: ^Navigation, controls: []widgets.Control, modal, scaffold: bool, shell: ^geometry.Scaffold_Layout) {
	scene := &nav.scene
	if modal && !nav.modal_open {
		nav.return_visible = scene.interaction.focus_visible
		nav.return_focus = scene.interaction.focused
		scene.interaction = {}
	} else if !modal && nav.modal_open {
		scene.interaction = {focused = nav.return_focus, focus_visible = nav.return_visible}
		nav.return_visible = false
		nav.return_focus = 0
	}
	nav.modal_open = modal
	if scaffold && !modal {
		scene^ = reconcile(scene^, shell^, controls, {})
		return
	}
	item, found := widgets.lookup(controls, scene.interaction.focused)
	if found && widgets.focusable(item) { return }
	if modal {
		scene.interaction = {focused = widgets.next_focus(controls, 0, false), focus_visible = nav.return_visible}
	} else {
		scene.interaction.focused = 0
	}
}

// Shell shortcuts are suspended while a modal owns the controls. Only a
// completed activation can cross the boundary into application messages.
dispatch :: proc(nav: ^Navigation, controls: []widgets.Control, scaffold: bool,
	shell: ^geometry.Scaffold_Layout, input: widgets.Input) -> (changed: bool, activated: Maybe(Control_Activated)) {
	before := nav.scene
	target: widgets.ID
	if scaffold && !nav.modal_open {
		if event, ok := route_scene(before, shell^, controls, {}, input).?; ok {
			nav.scene, target = scene_transition(before, event)
		}
	} else if event, ok := widgets.route(controls, before.interaction, input).?; ok {
		nav.scene.interaction, target = widgets.transition(before.interaction, event)
	}
	if target != 0 { activated = Control_Activated{target} }
	return nav.scene != before, activated
}
