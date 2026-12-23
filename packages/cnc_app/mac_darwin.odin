package cnc_app

import objc "core:sys/darwin/ObjectiveC"
import NS "vendor:darwin/AppKit"
import "core:strings"
import sdl "vendor:sdl3"
import ui "cnc:cnc_ui"

@(private)
mac_window :: proc(host: ^ui.Surface) -> ^NS.Window {
	return cast(^NS.Window)sdl.GetPointerProperty(sdl.GetWindowProperties(host.window), sdl.PROP_WINDOW_COCOA_WINDOW_POINTER, nil)
}

@(private)
configure_window :: proc(host: ^ui.Surface, name: cstring, transparent: bool) {
	window := mac_window(host)
	if window == nil { return }
	if name != nil {
		key := NS.String.stringWithUTF8String(name)
		_ = window->setFrameUsingName(key)
		_ = window->setFrameAutosaveName(key)
	}
	if transparent { window->setTitlebarAppearsTransparent(true) }
}

@(private)
reduce_motion :: proc() -> bool {
	return NS.Workspace.sharedWorkspace()->accessibilityDisplayShouldReduceMotion()
}

// Expose visible labels and control geometry. Never export editable field contents.
@(private)
publish_accessibility :: proc(host: ^ui.Surface, nodes: []Semantic_Node) {
	window := mac_window(host)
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
		case .Radio: role = NS.AT("AXRadioButton")
		}
		r := node.clip
		rect := window->convertRectToScreen({{f64(r.x),height-f64(r.y+r.h)}, {f64(r.w),f64(r.h)}})
		buffer := strings.clone_to_cstring(node.label)
		defer delete(buffer)
		title := NS.String.stringWithUTF8String(buffer)
		element := NS.AccessibilityElement.accessibilityElementWithRole(role, rect, title, view)
		(cast(^NS.Accessibility)element)->setAccessibilityEnabled(node.enabled)
		children->addObject(element)
	}
	(cast(^NS.Accessibility)view)->setAccessibilityChildren(cast(^NS.Array)children)
}

@(private)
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

@(private)
remove_view_menu :: proc(item: rawptr) {
	if item != nil { NS.Application.sharedApplication()->mainMenu()->removeItem(cast(^NS.MenuItem)item) }
}

@(private)
install_tray :: proc(host: ^ui.Surface, title: cstring) -> ^sdl.Tray {
	icon := sdl.CreateSurface(20,20,.RGBA8888)
	if icon == nil { return nil }
	defer sdl.DestroySurface(icon)
	_ = sdl.FillSurfaceRect(icon,nil,0)
	for rect in ([3]sdl.Rect{{2,11,4,7},{8,6,4,12},{14,2,4,16}}) {
		r := rect
		_ = sdl.FillSurfaceRect(icon,&r,sdl.MapSurfaceRGB(icon,72,136,228))
	}
	tray := sdl.CreateTray(icon,title)
	if tray == nil { return nil }
	menu := sdl.CreateTrayMenu(tray)
	if menu == nil { sdl.DestroyTray(tray); return nil }
	item := sdl.InsertTrayEntryAt(menu,-1,"Show window",sdl.TRAYENTRY_BUTTON)
	if item == nil { sdl.DestroyTray(tray); return nil }
	sdl.SetTrayEntryCallback(item,proc "c" (user: rawptr, _: ^sdl.TrayEntry) {
		window := cast(^sdl.Window)user
		_ = sdl.RestoreWindow(window)
		_ = sdl.RaiseWindow(window)
	},host.window)
	return tray
}

// Invoked on the main thread by an application effect. The menu runs modally.
@(private)
mac_select :: proc(host: ^ui.Surface, choices: []string, selected: int) -> int {
	window := mac_window(host)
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
