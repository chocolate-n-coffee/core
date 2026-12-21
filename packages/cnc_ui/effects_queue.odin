package cnc_ui

import "base:runtime"
import "core:sync"
import "core:thread"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

// A callback running on the UI thread. Call request_redraw after changing
// state used by the frame.
Surface_Task :: #type proc(host: ^Surface, data: rawptr)

// A retained mailbox may cross threads and outlive its window. Transfer each
// reference to one owner and release it once, after its final post.
Surface_Mailbox :: struct {
	queue: ^Surface_Queue,
	window: core.Window_ID,
}

@(private)
Surface_Queue :: struct {
	lock: sync.Mutex,
	wake_event: sdl.EventType,
	refs: int,
	closed: bool,
	windows: map[core.Window_ID]bool,
	items: [dynamic]Surface_Post,
}

@(private)
Surface_Post :: struct {
	window: core.Window_ID,
	task: Surface_Task,
	data: rawptr,
	dispose: proc(rawptr),
}

// Retain a reference for a worker from a live window on the UI thread.
retain_surface_mailbox :: proc(host: ^Surface) -> Surface_Mailbox {
	if host == nil || host.closing || host.loop.stopping { return {} }
	queue := host.loop.queue
	sync.mutex_lock(&queue.lock)
	queue.refs += 1
	sync.mutex_unlock(&queue.lock)
	return {queue, host.id}
}

// Release a reference on any thread once its owner has finished posting.
release_surface_mailbox :: proc(mailbox: Surface_Mailbox) {
	queue := mailbox.queue
	if queue == nil { return }
	sync.mutex_lock(&queue.lock)
	queue.refs -= 1
	last := queue.refs == 0
	sync.mutex_unlock(&queue.lock)
	if last {
		delete(queue.windows)
		delete(queue.items)
		free(queue, runtime.heap_allocator())
	}
}

// Send work to the window's UI thread. On success the queue owns the data
// and calls dispose after delivery or when discarding it at shutdown.
// On failure the caller still owns the data. The callback may borrow it
// for the duration of the call.
post_to_surface :: proc(mailbox: Surface_Mailbox, task: Surface_Task, data: rawptr = nil,
	dispose: proc(rawptr) = nil) -> bool {
	queue := mailbox.queue
	if queue == nil || task == nil { return false }
	sync.mutex_lock(&queue.lock)
	defer sync.mutex_unlock(&queue.lock)
	if queue.closed || !queue.windows[mailbox.window] { return false }

	was_empty := len(queue.items) == 0
	_, err := append(&queue.items, Surface_Post{mailbox.window, task, data, dispose})
	if err != nil { return false }
	if was_empty {
		event: sdl.Event
		event.type = queue.wake_event
		if !sdl.PushEvent(&event) {
			pop(&queue.items)
			return false
		}
	}
	return true
}

@(private)
register_surface_mailbox :: proc(queue: ^Surface_Queue, window: core.Window_ID) {
	sync.mutex_lock(&queue.lock)
	queue.windows[window] = true
	sync.mutex_unlock(&queue.lock)
}

@(private)
unregister_surface_mailbox :: proc(queue: ^Surface_Queue, window: core.Window_ID) {
	sync.mutex_lock(&queue.lock)
	delete_key(&queue.windows, window)
	sync.mutex_unlock(&queue.lock)
}

@(private)
take_surface_posts :: proc(queue: ^Surface_Queue, close := false) -> [dynamic]Surface_Post {
	sync.mutex_lock(&queue.lock)
	defer sync.mutex_unlock(&queue.lock)
	if close { queue.closed = true }
	items := queue.items
	if len(items) > 0 {
		queue.items = make([dynamic]Surface_Post, 0, 0, runtime.heap_allocator())
		return items
	}
	return nil
}

@(private)
close_surface_queue :: proc(queue: ^Surface_Queue) {
	items := take_surface_posts(queue, close = true)
	defer delete(items)
	for item in items {
		if item.dispose != nil { item.dispose(item.data) }
	}
}

@(private)
drain_surface_posts :: proc(loop: ^Surface_Loop) {
	items := take_surface_posts(loop.queue)
	defer delete(items)
	for item in items {
		if host := find_surface(loop, item.window); host != nil { item.task(host, item.data) }
		if item.dispose != nil { item.dispose(item.data) }
	}
}

@(private)
Surface_Work :: struct {
	mailbox: Surface_Mailbox,
	work: proc(rawptr),
	done: Surface_Task,
	data: rawptr,
	dispose: proc(rawptr),
}

// Start a background job from the UI thread. Work runs with its own Odin
// context. Done is optional and runs on the window's UI thread if it stays
// open. Data must live independently of the window. On success dispose
// runs once on the UI or worker thread, even if the window closes. On
// failure the caller still owns the data.
run_surface_worker :: proc(host: ^Surface, work: proc(rawptr), done: Surface_Task, data: rawptr = nil,
	dispose: proc(rawptr) = nil) -> bool {
	if work == nil { return false }
	mailbox := retain_surface_mailbox(host)
	if mailbox.queue == nil { return false }
	job := new(Surface_Work, runtime.heap_allocator())
	job^ = {mailbox, work, done, data, dispose}
	if thread.create_and_start_with_data(job, surface_worker_entry, self_cleanup = true) != nil {
		return true
	}
	free(job, runtime.heap_allocator())
	release_surface_mailbox(mailbox)
	return false
}

@(private)
surface_worker_entry :: proc(opaque: rawptr) {
	job := cast(^Surface_Work)opaque
	defer free(job, runtime.heap_allocator())
	defer release_surface_mailbox(job.mailbox)
	job.work(job.data)
	if !post_to_surface(job.mailbox, job.done, job.data, job.dispose) && job.dispose != nil {
		job.dispose(job.data)
	}
}
