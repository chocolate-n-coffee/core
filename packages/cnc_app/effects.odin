package cnc_app

import "base:runtime"
import "core:time"
import "core:strings"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

@(private)
Work :: struct($Input, $M: typeid) {
	input: Input,
	ref: state.Ref(M),
	execute: proc(Input) -> Maybe(M),
	result: Maybe(M),
	dispose: proc(Input, Maybe(M)),
}

// Call from Application.effect. The worker receives its own Odin context.
// On success dispose owns any referenced data in input and result and is
// called once, including when the window closes before delivery. The actor
// can copy data it needs to keep during its synchronous update.
worker :: proc(host: ^ui.Surface, ref: state.Ref($M), input: $Input,
	work: proc(Input) -> Maybe(M), dispose: proc(Input, Maybe(M)) = nil) -> bool {
	if work == nil || ref.id == 0 { return false }
	job := new(Work(Input, M), runtime.heap_allocator())
	job^ = {input = input, ref = ref, execute = work, dispose = dispose}
	started := ui.run_surface_worker(host,
		proc(data: rawptr) {
			current := cast(^Work(Input, M))data
			current.result = current.execute(current.input)
		},
		proc(host: ^ui.Surface, data: rawptr) {
			current := cast(^Work(Input, M))data
			if message, ready := current.result.?; ready && state.send(current.ref, message) { ui.request_redraw(host) }
		}, job,
		proc(data: rawptr) {
			current := cast(^Work(Input, M))data
			if current.dispose != nil { current.dispose(current.input, current.result) }
			free(current, runtime.heap_allocator())
		})
	if !started { free(job, runtime.heap_allocator()) }
	return started
}

@(private)
Scheduled_Message :: struct($M: typeid) { ref: state.Ref(M), message: M, dispose: proc(M) }

// The message is sent on the UI thread. A zero result leaves ownership
// with the caller. Cancel pending messages with ui.cancel_surface_timer.
send_after :: proc(host: ^ui.Surface, delay: time.Duration, ref: state.Ref($M), message: M,
	dispose: proc(M) = nil) -> ui.Surface_Timer_ID {
	if ref.id == 0 { return 0 }
	job := new(Scheduled_Message(M), runtime.heap_allocator())
	job^ = {ref, message, dispose}
	timer := ui.schedule_surface_timer(host, delay,
		proc(host: ^ui.Surface, data: rawptr) {
			current := cast(^Scheduled_Message(M))data
			if state.send(current.ref, current.message) { ui.request_redraw(host) }
		}, job,
		proc(data: rawptr) {
			current := cast(^Scheduled_Message(M))data
			if current.dispose != nil { current.dispose(current.message) }
			free(current, runtime.heap_allocator())
		})
	if timer == 0 { free(job, runtime.heap_allocator()) }
	return timer
}

// The worker owns a copy of the URL. Map a response on the worker thread.
// Copy bytes retained in a message. Disposal runs after delivery or shutdown.
HTTP_Job :: struct($M:typeid) {
	url: string,
	limit, timeout_ms: int,
	map_response: proc(HTTP_Response) -> M,
	dispose: proc(M),
}

http_get_async :: proc(host: ^ui.Surface, ref: state.Ref($M), url: string,
	map_response: proc(HTTP_Response) -> M, dispose: proc(M) = nil,
	limit := 1024*1024, timeout_ms := 10000) -> bool {
	if map_response == nil { return false }
	job := HTTP_Job(M){strings.clone(url,runtime.heap_allocator()),limit,timeout_ms,map_response,dispose}
	started := worker(host,ref,job,proc(j: HTTP_Job(M)) -> Maybe(M) {
		response := http_get(j.url,j.limit,j.timeout_ms)
		defer delete(response.body)
		return j.map_response(response)
	},proc(j: HTTP_Job(M),result: Maybe(M)) {
		delete(j.url,runtime.heap_allocator())
		if msg,ok := result.?; ok && j.dispose!=nil { j.dispose(msg) }
	})
	if !started { delete(job.url,runtime.heap_allocator()) }
	return started
}
