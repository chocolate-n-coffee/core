package cnc_ui

import "core:strings"
import "base:runtime"
import NS "vendor:darwin/AppKit"

foreign {
	cnc_dark :: proc() -> bool ---
	cnc_read :: proc() -> cstring ---
	cnc_write :: proc(s: cstring) -> bool ---
	cnc_edit :: proc(w: ^NS.Window, enabled: bool) ---
	cnc_area :: proc(w: ^NS.Window, drag: bool, x,y,width,height: f32) ---
	cnc_tray :: proc(w: ^NS.Window, title: cstring) -> rawptr ---
	cnc_untray :: proc(item: rawptr) ---
	cnc_dialog :: proc(window: ^NS.Window, kind: i32, multiple: bool, location,extensions: cstring,
		request: rawptr, done: proc "c" (rawptr,rawptr,i32)) -> bool ---
	cnc_path :: proc(urls: rawptr, index: i32) -> cstring ---
	cnc_release :: proc(handle: rawptr) ---
}

Tray :: distinct rawptr
install_tray :: proc(host: ^Surface, title: cstring) -> Tray { return Tray(cnc_tray(host.window,title)) }
destroy_tray :: proc(tray: ^Tray) {
	if tray^ != nil { cnc_untray(rawptr(tray^)); tray^ = nil }
}
surface_system_theme :: proc() -> System_Theme { return .Dark if cnc_dark() else .Light }

surface_clipboard_text :: proc(allocator := context.allocator) -> (string,bool) {
	value := cnc_read()
	if value == nil { return "",false }
	result,err := strings.clone(string(value),allocator)
	return result,err==nil
}
surface_set_clipboard_text :: proc(value: string) -> bool {
	if strings.contains_rune(value,0) { return false }
	s := strings.clone_to_cstring(value)
	defer delete(s)
	return cnc_write(s)
}
surface_set_text_input :: proc(host: ^Surface, enabled: bool) -> bool {
	if host == nil { return false }
	cnc_edit(host.window,enabled)
	return true
}
surface_set_text_input_area :: proc(host: ^Surface, r: Rect, cursor_offset: f32 = 0) -> bool {
	if host == nil { return false }
	cnc_area(host.window,false,r.x+cursor_offset,r.y,r.w,r.h)
	return true
}
set_drag_region :: proc(host: ^Surface, r: Rect) -> bool {
	if host == nil { return false }
	cnc_area(host.window,true,r.x,r.y,r.w,r.h)
	return true
}
show_surface_file_dialog :: proc(host: ^Surface, options: File_Dialog_Options,
	done: File_Dialog_Done, data: rawptr = nil) -> bool {
	if host == nil || host.closing || done == nil || strings.contains_rune(options.location,0) { return false }
	location := strings.clone_to_cstring(options.location)
	defer delete(location)
	patterns := make([dynamic]string)
	defer delete(patterns)
	for filter in options.filters {
		if filter.pattern=="*" { clear(&patterns); break }
		append(&patterns,filter.pattern)
	}
	joined := strings.join(patterns[:],";")
	defer delete(joined)
	extensions := strings.clone_to_cstring(joined)
	defer delete(extensions)
	request := new(Dialog_Request,runtime.heap_allocator())
	request^ = {mailbox=retain_surface_mailbox(host),done=done,data=data}
	if request.mailbox.queue==nil || !cnc_dialog(host.window,i32(options.kind),options.multiple,
		location,extensions,request,dialog_complete) {
		dispose_dialog(request)
		return false
	}
	return true
}

@(private)
Dialog_Request :: struct {
	mailbox: Surface_Mailbox,
	done: File_Dialog_Done,
	data,urls: rawptr,
	count: i32,
}

@(private)
dialog_complete :: proc "c" (user,urls: rawptr,count: i32) {
	context = runtime.default_context()
	request := cast(^Dialog_Request)user
	request.urls,request.count = urls,count
	if !post_to_surface(request.mailbox,deliver_dialog,user,dispose_dialog) { dispose_dialog(user) }
}

@(private)
deliver_dialog :: proc(host: ^Surface,user: rawptr) {
	request := cast(^Dialog_Request)user
	paths := make([]string,request.count)
	defer delete(paths)
	for &path,i in paths { path = string(cnc_path(request.urls,i32(i))) }
	request.done(host,request.data,{status=.Selected if len(paths)>0 else .Canceled,paths=paths,filter_index=-1})
}

@(private)
dispose_dialog :: proc(user: rawptr) {
	request := cast(^Dialog_Request)user
	cnc_release(request.urls)
	release_surface_mailbox(request.mailbox)
	free(request,runtime.heap_allocator())
}
