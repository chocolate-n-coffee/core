package desktop

import objc "core:sys/darwin/ObjectiveC"
import NS "vendor:darwin/AppKit"
import "core:strings"
import app "cnc:application"
import ui "cnc:cnc_ui"

configure_window :: proc(host: ^ui.Surface, name: cstring, transparent: bool) {
	window := ui.mac_window(host)
	if window == nil { return }
	if name != nil {
		key := NS.String.stringWithUTF8String(name)
		_ = window->setFrameUsingName(key)
		_ = window->setFrameAutosaveName(key)
	}
	if transparent { window->setTitlebarAppearsTransparent(true) }
}

reduce_motion :: proc() -> bool {
	return NS.Workspace.sharedWorkspace()->accessibilityDisplayShouldReduceMotion()
}

// Expose visible labels and control geometry. Never export editable field contents.
publish_accessibility :: proc(host: ^ui.Surface, nodes: []app.Semantic_Node) {
	window := ui.mac_window(host)
	if window == nil { return }
	view := window->contentView()
	children := NS.MutableArray.alloc()->init()
	defer children->release()
	height := view->bounds().size.height
	for node in nodes {
		if len(node.label) == 0 || node.clip.w <= 0 || node.clip.h <= 0 { continue }
		role := NS.AT("AXStaticText")
		#partial switch node.kind {
		case .Button, .Tab, .Menu_Item: role = NS.AT("AXButton")
		case .Checkbox, .Switch: role = NS.AT("AXCheckBox")
		case .Text_Field: role = NS.AT("AXTextField")
		case .Slider: role = NS.AT("AXSlider")
		case .Divider: role = NS.AT("AXSplitter")
		case .Radio: role = NS.AT("AXRadioButton")
		}
		r := node.clip
		rect := window->convertRectToScreen({{f64(r.x),height-f64(r.y+r.h)}, {f64(r.w),f64(r.h)}})
		buffer := strings.clone_to_cstring(node.label)
		defer delete(buffer)
		title := NS.String.stringWithUTF8String(buffer)
		element := NS.AccessibilityElement.accessibilityElementWithRole(role, rect, title, view)
		(cast(^NS.Accessibility)element)->setAccessibilityEnabled(node.enabled)
		if node.kind==.Menu_Item { (cast(^NS.Accessibility)element)->setAccessibilitySelected(node.selected) }
		(cast(^NS.Accessibility)element)->setAccessibilityFocused(node.focused)
		children->addObject(element)
	}
	(cast(^NS.Accessibility)view)->setAccessibilityChildren(cast(^NS.Array)children)
}

install_view_menu :: proc() -> rawptr {
	bar := NS.Application.sharedApplication()->mainMenu()
	if bar == nil || bar->itemWithTitle(NS.AT("View")) != nil { return nil }
	root := bar->addItemWithTitle(NS.AT("View"), nil, NS.AT(""))
	menu := NS.Menu.alloc()->initWithTitle(NS.AT("View"))
	defer menu->release()
	_ = menu->addItemWithTitle(NS.AT("Zoom"), objc.sel_registerName("performZoom:"), NS.AT(""))
	_ = menu->addItemWithTitle(NS.AT("Toggle Full Screen"), objc.sel_registerName("toggleFullScreen:"), NS.AT(""))
	root->setSubmenu(menu)
	return root
}

remove_view_menu :: proc(item: rawptr) {
	if item != nil { NS.Application.sharedApplication()->mainMenu()->removeItem(cast(^NS.MenuItem)item) }
}

// Invoked on the main thread by an application effect. The menu runs modally.
mac_select :: proc(host: ^ui.Surface, choices: []string, selected: int) -> int {
	window := ui.mac_window(host)
	if window == nil { return -1 }
	view := window->contentView()
	point := window->mouseLocationOutsideOfEventStream()
	button := NS.PopUpButton.alloc()->initWithFrame({point,{180,26}},false)
	if button == nil { return -1 }
	defer button->release()
	for title in choices {
		name := strings.clone_to_cstring(title,context.temp_allocator)
		button->addItemWithTitle(NS.String.stringWithUTF8String(name))
	}
	button->selectItemAtIndex(NS.Integer(selected))
	cell := cast(^NS.PopUpButtonCell)button->cell()
	cell->performClickWithFrame({point,{180,26}},view)
	return int(button->indexOfSelectedItem())
}

ready :: proc(host: ^ui.Surface, title, name: cstring, transparent, view_menu, tray: bool) -> (rawptr,ui.Tray) {
	configure_window(host,name,transparent)
	menu: rawptr
	icon: ui.Tray
	if view_menu { menu = install_view_menu() }
	if tray { icon = ui.install_tray(host,title) }
	return menu,icon
}
