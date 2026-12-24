package cnc_app

import ui "cnc:cnc_ui"

file_picker :: ui.show_surface_file_dialog
File_Dialog_Options :: ui.File_Dialog_Options
File_Dialog_Result :: ui.File_Dialog_Result

// Call from an effect. Returns the current choice on cancel, -1 if unavailable.
native_select :: proc(host: ^ui.Surface, choices: []string, selected: int) -> int {
	if host == nil || len(choices) == 0 || selected < -1 || selected >= len(choices) { return -1 }
	when ODIN_OS == .Darwin { return mac_select(host,choices,selected) }
	else { return -1 }
}
set_drag_region :: ui.set_drag_region
