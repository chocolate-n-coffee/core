package cnc_ui

import "base:runtime"
import "core:c"
import "core:strings"
import sdl "vendor:sdl3"

File_Dialog_Kind :: enum { Open_File, Save_File, Open_Folder }
File_Dialog_Status :: enum { Selected, Canceled, Failed }
File_Dialog_Filter :: struct {
	name: string,
	// File extensions separated by semicolons, or "*" for all files.
	pattern: string,
}

File_Dialog_Options :: struct {
	kind: File_Dialog_Kind,
	filters: []File_Dialog_Filter,
	location: string,
	// Allows multiple selections when opening files or folders.
	multiple: bool,
}

File_Dialog_Result :: struct {
	status: File_Dialog_Status,
	paths: []string,
	// -1 when the platform does not report a selected filter.
	filter_index: int,
	error: string,
}

File_Dialog_Done :: #type proc(host: ^Surface, data: rawptr, result: File_Dialog_Result)

@(private)
File_Dialog_Request :: struct {
	mailbox: Surface_Mailbox,
	done: File_Dialog_Done,
	data: rawptr,
	filters: []sdl.DialogFileFilter,
	location: cstring,
	result: File_Dialog_Result,
}

// Launch a platform file dialog on the UI thread. After selection, cancellation,
// or an OS error, done runs on the UI thread if the host remains open. Clone
// result strings to retain them. A false return means the dialog was not opened.
show_surface_file_dialog :: proc(host: ^Surface, options: File_Dialog_Options,
	done: File_Dialog_Done, data: rawptr = nil) -> bool {
	if done == nil || len(options.filters) > int(max(c.int)) || strings.contains_rune(options.location, 0) {
		return false
	}
	mailbox := retain_surface_mailbox(host)
	if mailbox.queue == nil { return false }

	heap := runtime.heap_allocator()
	request := new(File_Dialog_Request, heap)
	request^ = {mailbox = mailbox, done = done, data = data}
	err: runtime.Allocator_Error
	if options.location != "" {
		request.location, err = strings.clone_to_cstring(options.location, heap)
		if err != nil { destroy_file_dialog_request(request); return false }
	}
	if options.kind != .Open_Folder {
		request.filters, err = make([]sdl.DialogFileFilter, len(options.filters), heap)
		if err != nil { destroy_file_dialog_request(request); return false }
		for filter, i in options.filters {
			if strings.contains_rune(filter.name, 0) || strings.contains_rune(filter.pattern, 0) {
				destroy_file_dialog_request(request)
				return false
			}
			request.filters[i].name, err = strings.clone_to_cstring(filter.name, heap)
			if err != nil { destroy_file_dialog_request(request); return false }
			request.filters[i].pattern, err = strings.clone_to_cstring(filter.pattern, heap)
			if err != nil { destroy_file_dialog_request(request); return false }
		}
	}
	filters := raw_data(request.filters)
	count := c.int(len(request.filters))
	switch options.kind {
	case .Open_File:
		sdl.ShowOpenFileDialog(file_dialog_callback, request, host.window, filters, count,
			request.location, options.multiple)
	case .Save_File:
		sdl.ShowSaveFileDialog(file_dialog_callback, request, host.window, filters, count, request.location)
	case .Open_Folder:
		sdl.ShowOpenFolderDialog(file_dialog_callback, request, host.window, request.location, options.multiple)
	}
	return true
}

@(private)
file_dialog_callback :: proc "c" (data: rawptr, paths: [^]cstring, filter: c.int) {
	context = runtime.default_context()
	request := cast(^File_Dialog_Request)data
	heap := runtime.heap_allocator()
	request.result.filter_index = int(filter)
	if paths == nil {
		request.result.status = .Failed
		request.result.error = strings.clone(string(sdl.GetError()), heap)
	} else if paths[0] == nil {
		request.result.status = .Canceled
	} else {
		count := 0
		for paths[count] != nil { count += 1 }
		request.result.status = copy_file_dialog_paths(&request.result.paths, paths[:count], heap)
	}

	if !post_to_surface(request.mailbox, deliver_file_dialog_result, request, destroy_file_dialog_request) {
		destroy_file_dialog_request(request)
	}
}

@(private)
deliver_file_dialog_result :: proc(host: ^Surface, data: rawptr) {
	request := cast(^File_Dialog_Request)data
	result := request.result
	if result.status == .Failed {
		result.paths = nil
		if result.error == "" { result.error = "Unable to read file dialog result" }
	}
	request.done(host, request.data, result)
}

@(private)
copy_file_dialog_paths :: proc(output: ^[]string, paths: []cstring, heap: runtime.Allocator) -> File_Dialog_Status {
	strings_copy, err := make([]string, len(paths), heap)
	if err != nil { return .Failed }
	output^ = strings_copy
	for path, i in paths {
		strings_copy[i], err = strings.clone(string(path), heap)
		if err != nil { return .Failed }
	}
	return .Selected
}

@(private)
destroy_file_dialog_request :: proc(data: rawptr) {
	request := cast(^File_Dialog_Request)data
	heap := runtime.heap_allocator()
	for filter in request.filters {
		delete(filter.name, heap)
		delete(filter.pattern, heap)
	}
	for path in request.result.paths { delete(path, heap) }
	delete(request.filters, heap)
	delete(request.location, heap)
	delete(request.result.paths, heap)
	delete(request.result.error, heap)
	release_surface_mailbox(request.mailbox)
	free(request, heap)
}
