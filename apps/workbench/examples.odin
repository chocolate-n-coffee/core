package main

import "core:fmt"
import "core:strings"
import "cnc:blocks/floating"
import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

example_code :: "main :: proc() {\n    count := 42\n    // Save the draft\n    save(\"notes\", count)\n}"
sample_rows := [3]app.Table_Row{{{"Notes","Draft"},1},{{"Archive","Ready"},2},{{"Research","Draft"},3}}
Sample :: struct { name, help: string, height: f32 }
samples := [?]Sample{
	{"Button", "Switch the model picker between labeled and icon-only modes.", 0},
	{"Accordion", "Expand a section to read its content.", 0},
	{"Alert", "Switch between success and error feedback.", 0},
	{"Alert Dialog", "Confirm or cancel an operation. Escape cancels.", 0},
	{"Aspect Ratio", "The frame follows its available width at 16:9 or 4:3.", 190},
	{"Attachment", "Open a file or remove the attachment.", 0},
	{"Avatar", "Initials are drawn at the current display scale.", 0},
	{"Badge", "Display a compact status label.", 0},
	{"Breadcrumb", "Navigate back to a parent folder.", 0},
	{"Bubble", "Change the alignment of an incoming or outgoing bubble.", 0},
	{"Button Group", "Group related actions horizontally or vertically.", 0},
	{"Calendar", "Navigate months and select a day.", 385},
	{"Card", "Compose a heading, body and action.", 185},
	{"Carousel", "Use the previous and next controls to switch slides.", 210},
	{"Chart", "Compare signed values in bars, lines and filled areas.", 220},
	{"Checkbox", "Click or press space to toggle.", 0},
	{"Code Block", "Syntax colours follow the active theme.", 190},
	{"Collapsible", "Show and hide supporting information.", 0},
	{"Combobox", "Open the list and filter by typing a team name.", 0},
	{"Command", "Search and choose a command in a modal.", 0},
	{"Context Menu", "Right-click the trigger or activate it from the keyboard.", 0},
	{"Data Table", "Filter the rows or click Name to sort.", 252},
	{"Date Picker", "Choose a date in the calendar popup.", 0},
	{"Dialog", "Open a modal and dismiss it with Escape.", 0},
	{"Direction", "Change the order of a horizontal group between LTR and RTL.", 0},
	{"Drawer", "Open a bottom panel and dismiss it outside the panel.", 0},
	{"Dropdown Menu", "Select an action from the menu.", 0},
	{"Empty", "Invite the user to create their first item.", 185},
	{"Field", "Toggle the validation message with State B.", 0},
	{"Hover Card", "Hover or focus the trigger for a preview.", 0},
	{"Glass", "Switch rooms, scroll the thread and type a multiline reply. Hide the sidebar for more space.", 360},
	{"Input", "Enter text. Undo and redo use the platform shortcuts.", 0},
	{"Input Group", "Compose an editable field with leading and trailing actions.", 0},
	{"Input OTP", "Type or paste up to six digits.", 0},
	{"Item", "Combine an avatar, description and action.", 0},
	{"Kbd", "Show the keyboard shortcut next to a command.", 0},
	{"Label", "Use the second state to mark a required field.", 0},
	{"Marker", "Separate activity by date.", 0},
	{"Menubar", "Open the workspace menu to switch accounts.", 0},
	{"Message", "Display the sender, message and time.", 0},
	{"Message Scroller", "State B follows the latest message. State A allows manual scrolling.", 215},
	{"Native Select", "Choose an option in the macOS system popup. Requires a native window.", 0},
	{"Navigation Menu", "Select a workspace from a horizontal menu.", 0},
	{"Pagination", "Move between two pages.", 0},
	{"Popover", "Show a panel anchored below the trigger.", 0},
	{"Progress", "Switch between partial and complete progress.", 0},
	{"Questionnaire", "Choose a plan and submit the form.", 210},
	{"Radio Group", "Use arrow keys to select an option.", 0},
	{"Resizable", "Drag the divider or adjust it with the keyboard.", 180},
	{"Scroll Area", "Scroll the clipped list.", 190},
	{"Select", "Choose the active workspace.", 0},
	{"Separator", "Divide neighbouring content.", 0},
	{"Sheet", "Open a side panel. State B changes the edge.", 0},
	{"Sidebar", "Use the toolbar to collapse the gallery or press Cmd B to hide it. Expand Projects below.", 250},
	{"Skeleton", "Show placeholders while loading.", 0},
	{"Slider", "Drag or use the arrow keys to adjust the value.", 0},
	{"Spinner", "Animation honours the reduced motion preference.", 0},
	{"Switch", "Change the notification preference.", 0},
	{"Table", "Use Name to sort the rows.", 198},
	{"Tabs", "Select an active tab with the mouse or keyboard.", 0},
	{"Textarea", "Grow from one to seven rows, then scroll.", 198},
	{"Toast", "Show a temporary notice and dismiss it.", 0},
	{"Toggle", "Switch a button between active and inactive.", 0},
	{"Toggle Group", "Choose one of two related actions.", 0},
	{"Tooltip", "Hover the action for a hint.", 0},
	{"Trace", "Expand a step to inspect the result.", 220},
	{"Typography", "Compare the theme type scale.", 190},
	{"Icons", "Vector symbols use the Canvas API and inherit theme colours.", 0},
	{"Titlebar", "Custom title row with window actions supplied by the app.", 0},
	{"Toolbar", "Group frequently used actions.", 0},
	{"Status Bar", "Show document and cursor status.", 0},
	{"Inspector", "Group related properties.", 210},
	{"Dock Panel", "Detach the Workbench inspector into a separate window.", 0},
	{"Tree View", "Expand a folder to reveal its children.", 0},
	{"Tab Bar", "Drag a tab onto its neighbour to reorder or detach the selected tab.", 0},
	{"Color Picker", "Choose a theme colour.", 0},
	{"File Picker", "Choose a file through the platform dialog.", 0},
	{"Rich Text Editor", "Edit Markdown on the left and preview the result on the right.", 260},
	{"Code Editor", "Edit Odin code with a line gutter and syntax highlighting.", 244},
	{"Property Grid", "Edit the document title and visibility.", 0},
	{"Virtual Data Grid", "Only visible rows are built. Scroll to inspect more records.", 260},
}

sample_view :: proc(ctx:^Context,s:Snapshot) -> Widget {
	g := s.gallery
	p := ctx.theme.colors
	alt := g.variant == 1
	checked := g.checked != alt
	open, close, check := demo(.Open),demo(.Close),demo(.Check)
	buffer := g.input
	value := string(buffer[:g.used])
	trigger := app.button(ctx,"Open",open,variant=.Primary)
	detail := app.text(ctx,"Shared with your team",wrap=true)
	panel := app.card(ctx,{detail,app.button(ctx,"Done",close)})
	save := app.button(ctx,"Saved" if g.checked else "Save",check,variant=.Primary)
	input := app.text_field(ctx,value,change_input,"Type here")
	choices := [2]app.Choice(Message){
		{label="Personal",message=demo(.Choose,0),key=1,selected=g.choice==0},
		{label="Team",message=demo(.Choose,1),key=2,selected=g.choice==1},
	}
	if g.swapped { choices[0],choices[1] = choices[1],choices[0] }
	filtered := make([dynamic]app.Choice(Message),ctx.allocator)
	if samples[g.index].name == "Combobox" {
		for option in choices {
			if strings.contains(strings.to_lower(option.label,ctx.allocator),strings.to_lower(value,ctx.allocator)) { append(&filtered,option) }
		}
	}
	columns := make([]app.Table_Column(Message),2,ctx.allocator)
	columns[0],columns[1] = {title="Name",sort=demo(.Sort)},{title="State"}
	rows := sample_rows[:]
	ordered,_ := app.query_rows(ctx,rows[:],{sort=g.sorted,descending=g.descending})
	many: []app.Table_Row
	if samples[g.index].name == "Virtual Data Grid" {
		many = make([]app.Table_Row,500,ctx.allocator)
		for &r,i in many { r = {rows[i%3].cells,core.ID(i+1)} }
	}
	switch samples[g.index].name {
	case "Button":
		picker := app.button(ctx,"Choose model" if !checked else "Model selected",check,key=197,
			variant=.Outline if alt else .Primary)
		picker.icons = {leading=app.Icon.Settings,trailing=app.Icon.Down,size=14,gap=5,
			icon_only=alt || ctx.viewport.w<320}
		picker.font_size = 13
		return app.column(ctx,{app.sized(picker,core.fixed(156),core.fixed(29)),
			app.button(ctx,"Saved" if g.checked else "Save changes",check,variant=.Outline)},6)
	case "Accordion":
		return app.accordion(ctx,{{label="What is CNC?",open=g.checked,toggle=check,
			body=detail}})
	case "Alert":
		return app.alert(ctx,"Workspace", "Sync failed" if alt else "All changes saved",
			.Error if alt else .Success)
	case "Alert Dialog":
		return app.alert_dialog(ctx,trigger,g.open,"Remove draft?",
			"This will clear the draft.",close,check,"Remove")
	case "Aspect Ratio":
		return app.sized(app.aspect_ratio(ctx,4.0/3 if alt else 16.0/9,
			app.surface(app.stack(ctx,{detail},.Center),p.hover)),core.fixed(200))
	case "Attachment":
		return app.attachment(ctx,"notes.md","Markdown · 2 KB",demo(.File),
			check) if !g.checked else app.button(ctx,"Restore",check)
	case "Avatar":
		return app.row(ctx,{app.avatar(ctx,"TQ"),app.avatar(ctx,"CN",56),app.avatar(ctx,
			"A",72)},12)
	case "Badge":
		return app.row(ctx,{app.badge(ctx,"Draft"),app.badge(ctx,"Reviewed"),
			app.badge(ctx,"Live")},8)
	case "Breadcrumb":
		return app.breadcrumb(ctx,{{label="Workspace",navigate=check},{label="Documents",
			navigate=check},{label="Notes"}})
	case "Bubble":
		return app.bubble(ctx,detail,alt)
	case "Button Group":
		return app.button_group(ctx,{app.button(ctx,"Copy",check),app.button(ctx,"Move",
			check),app.button(ctx,"Archive",check)},alt)
	case "Calendar":
		return app.calendar(ctx,g.month,g.date,choose_date,navigate_month)
	case "Card":
		return app.card(ctx,{app.typography(ctx,"Workspace",.Heading),detail,save})
	case "Carousel":
		return app.carousel(ctx,{app.alert(ctx,"First","Create a project"),app.alert(ctx,
			"Second","Run the application")},g.choice,demo(.Choose,0),demo(.Choose,1))
	case "Chart":
		style := .Area if alt else .Line if g.checked else app.Chart_Style.Bars
		plot := app.chart(ctx,{12,-4,8,20,3,18,9},style,140,description="Weekly changes")
		return app.column(ctx,{plot,
			app.toggle(ctx,"Line chart",g.checked,check,disabled=alt)},8)
	case "Checkbox":
		return app.checkbox(ctx,"Remember this workspace",checked,check)
	case "Code Block":
		return app.code_block(ctx,example_code)
	case "Collapsible":
		return app.collapsible(ctx,app.button(ctx,"Details",check),detail,checked)
	case "Combobox":
		return app.combobox(ctx,app.row(ctx,{input,trigger},8),filtered[:],g.open,close)
	case "Command":
		return app.search_commands(ctx,trigger,{{title="Save workspace",message=check},
			{title="Close palette",message=close}},value,change_input,g.open,close)
	case "Context Menu":
		return app.context_menu(ctx,trigger,choices[:],g.open,open,close)
	case "Data Table":
		return app.column(ctx,{input,app.expanded(app.data_table(ctx,columns[:],rows[:],
			{filter=value,sort=g.sorted,descending=g.descending}))},8,align=.Stretch)
	case "Date Picker":
		return app.date_picker(ctx,app.button(ctx,fmt.aprintf("%d/%d/%d",g.date.year,
			g.date.month,g.date.day,allocator=ctx.allocator),open),g.month,g.date,
			choose_date,navigate_month,g.open,close)
	case "Dialog":
		return app.dialog(ctx,trigger,panel,g.open,close)
	case "Direction":
		return app.direction(ctx,{save,app.button(ctx,"Cancel",check)},
			.RTL if alt else .LTR,8)
	case "Drawer":
		return app.drawer(ctx,trigger,panel,g.open,close)
	case "Dropdown Menu":
		choices[0].icons = {leading=app.Icon.Folder,trailing=app.Icon.Next,size=14,gap=6}
		return app.dropdown_menu(ctx,trigger,choices[:],g.open,close)
	case "Empty":
		return app.empty_state(ctx,"No projects","Create a workspace to get started.",save)
	case "Field":
		return app.field(ctx,"Project",input,
			"Name is required" if alt else "Visible to your team",alt)
	case "Hover Card":
		return app.hover_card(ctx,app.button(ctx,"Team profile",check),app.card(ctx,
			{detail}))
	case "Glass":
		room := choices[g.choice].label
		thread := make([dynamic]Widget, ctx.allocator)
		inset := f32(0) if g.checked else f32(162)
		append(&thread, app.sized(app.text(ctx,""), core.grow(), core.fixed(56)))
		if g.sent_len > 0 && g.sent_room == g.choice {
			append(&thread, app.message(ctx,"You",string(g.sent[:g.sent_len]),"Now",true))
		}
		for i in 0..<4 {
			append(&thread, app.message(ctx,room,"Can you review the draft?","09:40"),
				app.message(ctx,"You","I'll check the latest changes.","09:42",true),
				app.code_block(ctx,"save(\"notes\", draft)","notes.odin"))
		}
		append(&thread, app.sized(app.text(ctx,""), core.grow(), core.fixed(154)))
		content := app.column(ctx,thread[:],8,{inset+12,0,12,0},.Stretch)
		history := app.scroll_view(ctx,content,core.ID(40+g.choice))
		bar := floating.toolbar(ctx,{
			app.button(ctx,"Show rooms" if g.checked else "Hide rooms",check,variant=.Ghost),
			app.sized(app.text(ctx,room),core.grow()),
			app.select_control(ctx,"Room",choices[:],g.open,open,close),
		})
		reply := floating.composer(ctx,value,change_input,demo(.Send),45)
		controls := app.column(ctx,{bar,app.expanded(app.text(ctx,"")),reply},align=.Stretch)
		nav := floating.sidebar(ctx,"ROOMS",choices[:],44)
		layer := app.row(ctx,{app.sized(nav,core.fixed(150)),app.expanded(controls)},12,.Stretch)
		if g.checked { layer = controls }
		return app.expanded(app.stack(ctx,{app.surface(history,p.canvas),app.padding(ctx,8,app.expanded(layer))}))
	case "Input":
		return app.text_field(ctx,value,change_input,"Type here")
	case "Input Group":
		return app.input_group(ctx,app.icon(ctx,.Search),input,save)
	case "Input OTP":
		return app.input_otp(ctx,value,change_input)
	case "Item":
		return app.item(ctx,"Team workspace","Two members",app.avatar(ctx,"TW"),save)
	case "Kbd":
		return app.row(ctx,{app.text(ctx,"Search"),app.kbd(ctx,"Cmd"),app.kbd(ctx,"K")},6)
	case "Label":
		return app.label(ctx,"Email address",alt)
	case "Marker":
		return app.marker(ctx,"Today")
	case "Menubar":
		return app.menubar(ctx,{{title="Workspace",show=open,choices=choices[:]}},
			0 if g.open else -1,close)
	case "Message":
		return app.message(ctx,"Morgan","The build is ready.","09:42",alt)
	case "Message Scroller":
		return app.message_scroller(ctx,{app.message(ctx,"Morgan","Ready for review?",
			"09:40"),app.message(ctx,"Me","Yes, opening it now.","09:41",true),
			app.marker(ctx,"Today"),app.message(ctx,"Morgan","Thanks!","09:43")},alt)
	case "Native Select":
		return app.button(ctx,choices[g.choice].label,demo(.Native,g.choice))
	case "Navigation Menu":
		return app.navigation_menu(ctx,choices[:])
	case "Pagination":
		return app.pagination(ctx,"Page 1" if g.choice==0 else "Page 2",demo(.Choose,0),
			demo(.Choose,1),g.choice>0,g.choice<1)
	case "Popover":
		return app.popover(ctx,trigger,panel,g.open,close)
	case "Progress":
		return app.progress(ctx,1 if alt else g.value)
	case "Questionnaire":
		return app.questionnaire(ctx,{{prompt="Which plan?",choices=choices[:],group=17}},
			check)
	case "Radio Group":
		return app.radio_group(ctx,choices[:],4)
	case "Resizable":
		return app.split_pane(ctx,app.surface(detail,p.hover),app.surface(app.text(ctx,
			"Preview"),p.sidebar),g.value,change_value)
	case "Scroll Area":
		return app.scroll_view(ctx,app.column(ctx,{detail,detail,detail,detail,detail,
			detail,detail,detail,detail,detail},8))
	case "Select":
		return app.select_control(ctx,choices[g.choice].label,choices[:],g.open,open,close)
	case "Separator":
		return app.column(ctx,{detail,app.separator(ctx),detail},12,align=.Stretch)
	case "Sheet":
		return app.sheet(ctx,trigger,panel,g.open,close,alt)
	case "Sidebar":
		items := [?]app.Choice(Message){
			choices[0], choices[1],
			{label="Projects",message=demo(.Close if g.open else .Open),key=3},
			{label="Design",message=demo(.Choose,1),key=4},
		}
		details := [?]app.Sidebar_Detail{
			{icon="◇"}, {icon="◎",badge="3"},
			{icon="▾" if g.open else "▸",group="FOLDERS"}, {depth=1},
		}
		return app.sidebar(ctx,"WORKSPACES",items[:4 if g.open else 3],details=details[:])
	case "Skeleton":
		return app.column(ctx,{app.skeleton(ctx,260,20),app.skeleton(ctx,190,16),
			app.skeleton(ctx,110,16)},8)
	case "Slider":
		return app.row(ctx,{app.slider(ctx,g.value,change_value),app.text(ctx,
			fmt.aprintf("%.0f%%",g.value*100,allocator=ctx.allocator))},10)
	case "Spinner":
		return app.row(ctx,{app.spinner(ctx,32),app.text(ctx,"Saving changes")},10)
	case "Switch":
		return app.switch_control(ctx,"Notifications",checked,check)
	case "Table":
		return app.table(ctx,columns[:],ordered)
	case "Tabs":
		return app.tabs(ctx,choices[:],6)
	case "Textarea":
		composer := app.textarea(ctx,value,change_input,"Notes",min_rows=1,max_rows=7)
		stack := app.column(ctx,{composer})
		stack.box.height = core.fixed(170)
		stack.box.justify = .End
		return stack
	case "Toast":
		return app.toast(ctx,trigger,"Workspace saved",g.open,close)
	case "Toggle":
		return app.toggle(ctx,"Pin",checked,check)
	case "Toggle Group":
		return app.toggle_group(ctx,choices[:])
	case "Tooltip":
		return app.tooltip(ctx,save,"Save the current workspace")
	case "Trace":
		return app.trace(ctx,{{title="Compile",detail="8 modules built",duration="82 ms",
			open=checked,toggle=check,tone=.Success}})
	case "Typography":
		tokens := ctx.theme
		tokens.styles[.Heading] = {size=15,weight=700,line_height=22}
		tokens.styles[.Message] = {size=13,line_height=20}
		tokens.styles[.Metadata] = {size=12,line_height=18}
		tokens.styles[.Code] = {size=13,line_height=20,face=.Mono}
		return app.theme_scope(app.column(ctx,{
			app.styled(app.text(ctx,"Project notes"),.Heading),
			app.styled(app.text(ctx,"Draft ready for review"),.Message),
			app.styled(app.text(ctx,"Today at 09:42"),.Metadata),
			app.styled(app.text(ctx,"count := 42"),.Code)},6),tokens)
	case "Icons":
		a := theme.Color{238,106,51,255}
		b := theme.Color{51,143,215,190}
		pixels := make([]theme.Color,4,ctx.allocator)
		pixels[0],pixels[1],pixels[2] = a,b,a
		mark := new(app.Icon_Asset,ctx.allocator)
		mark^ = {side=2,pixels=pixels}
		mask := new(app.Icon_Asset,ctx.allocator)
		mask^ = {side=2,pixels=pixels,mask=true}
		small := app.button(ctx,"Small mark",check,variant=.Ghost)
		small.icons = {leading=mask,trailing=mark,size=14,gap=4}
		large := app.button(ctx,"Large mark",check,variant=.Ghost)
		large.icons = {leading=mask,trailing=mark,size=20,gap=4}
		return app.column(ctx,{app.sized(small,core.fixed(161),core.fixed(29)),
			app.sized(large,core.fixed(163),core.fixed(30))},5.5)
	case "Titlebar":
		return app.titlebar(ctx,"Notes",{save})
	case "Toolbar":
		return app.toolbar(ctx,{app.icon(ctx,.Folder),save,app.button(ctx,"Archive",check)})
	case "Status Bar":
		return app.status_bar(ctx,"Saved","Line 2, Column 4")
	case "Inspector":
		return app.inspector(ctx,"Document",{input,app.checkbox(ctx,"Read only",checked,
			check)})
	case "Dock Panel":
		if s.detached { return app.button(ctx,"Dock inspector",Message{action=.Dock}) }
		return app.dock_panel(ctx,"Inspector",detail,false,Message{action=.Detach})
	case "Tree View":
		return app.tree(ctx,{{label="Sources",activate=check,expanded=checked,
			children={{label="main.odin",activate=check}}}})
	case "Tab Bar":
		if s.detached { return app.button(ctx,"Dock tab",Message{action=.Dock}) }
		return app.column(ctx,{
			app.tab_bar(ctx,choices[:],7,proc(_,_:int)->Message{return demo(.Swap)},Message{action=.Detach}),
			app.text(ctx,"Team" if g.choice==1 else "Personal"),
		},8)
	case "Color Picker":
		return app.color_picker(ctx,{{"Accent",p.accent},{"Success",p.success}},g.color,
			proc(c:theme.Color)->Message{return {action=.Gallery,demo=.Color,color=c}})
	case "File Picker":
		return app.column(ctx,{app.button(ctx,"Choose file",demo(.File)),app.text(ctx,
			value,wrap=true)},8)
	case "Rich Text Editor":
		return app.rich_text_editor(ctx,value,change_input)
	case "Code Editor":
		return app.code_editor(ctx,value,change_input)
	case "Property Grid":
		return app.property_grid(ctx,{{"Title",input},{"Visible",app.switch_control(ctx,
			"Published",checked,check)}})
	case "Virtual Data Grid":
		return app.virtual_table(ctx,columns[:],many)
	}
	return {}
}
