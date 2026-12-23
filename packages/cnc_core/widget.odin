package cnc_core

import controls "../domain/interaction"

ID :: controls.ID
Typeface :: controls.Typeface
Role :: controls.Role
Zone :: controls.Zone
Text_Measure_Proc :: controls.Text_Measure_Proc
Text_Measurer :: controls.Text_Measurer
Button_Metrics :: controls.Button_Metrics
Tab_Metrics :: controls.Tab_Metrics
Style_Metrics :: controls.Style_Metrics
DEFAULT_METRICS :: controls.DEFAULT_METRICS
Control :: controls.Control
measure_text :: controls.measure_text
button_size :: controls.button_size
button :: controls.button
Tab_Item :: controls.Tab_Item
tabs :: controls.tabs
Input_Kind :: controls.Input_Kind
Key :: controls.Key
Input :: controls.Input
Interaction :: controls.Interaction
Widget_Event_Kind :: controls.Widget_Event_Kind
Widget_Event :: controls.Widget_Event
find_control :: controls.find_control
lookup :: controls.lookup
hit :: controls.hit
route :: controls.route
transition :: controls.transition
focusable :: controls.focusable
grouped :: controls.grouped
tab_stop :: controls.tab_stop
next_focus :: controls.next_focus
next_tab :: controls.next_tab

// A range of drawing work in the previous frame, owned by the canvas.
Paint_Span :: struct {
	frame, generation: u64,
	first, end, batch: int,
}
