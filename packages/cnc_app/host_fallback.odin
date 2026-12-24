#+build !darwin
package cnc_app

import ui "cnc:cnc_ui"

// Defaults for hosts that do not provide AppKit window services.
desktop_ready :: proc(_: ^ui.Surface, _: cstring, _: cstring, _: bool, _: bool, _: bool) -> (rawptr,ui.Tray) { return nil,{} }
desktop_stop :: proc(_: rawptr) {}
desktop_reduced_motion :: proc() -> bool { return false }
desktop_accessibility :: proc(_: ^ui.Surface, _: []Semantic_Node) {}
desktop_select :: proc(_: ^ui.Surface, _: []string, _: int) -> int { return -1 }
