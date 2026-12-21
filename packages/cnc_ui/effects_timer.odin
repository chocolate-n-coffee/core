package cnc_ui

import "core:time"
import core "cnc:cnc_core"
import sdl "vendor:sdl3"

Surface_Timer_ID :: distinct u64

@(private)
Surface_Timer :: struct {
	id: Surface_Timer_ID,
	due_ns: u64,
	post: Surface_Post,
}

// Schedule a one-shot UI callback using a monotonic deadline. A zero or
// negative delay requests the next pass through the event loop. On success
// dispose runs after delivery, cancellation, or window close. On failure
// (ID zero) the caller still owns the data.
schedule_surface_timer :: proc(host: ^Surface, delay: time.Duration, task: Surface_Task,
	data: rawptr = nil, dispose: proc(rawptr) = nil) -> Surface_Timer_ID {
	if host == nil || host.closing || host.loop.stopping || task == nil { return 0 }
	loop := host.loop
	if loop.next_timer == max(Surface_Timer_ID) { return 0 }
	loop.next_timer += 1
	now := sdl.GetTicksNS()
	due := now + min(u64(max(delay, 0)), max(u64) - now)
	_, err := append(&loop.timers, Surface_Timer{loop.next_timer, due, {host.id, task, data, dispose}})
	return loop.next_timer if err == nil else 0
}

// Cancel a pending timer associated with this window. Call on the UI thread.
cancel_surface_timer :: proc(host: ^Surface, id: Surface_Timer_ID) -> bool {
	if host == nil || id == 0 { return false }
	for timer, i in host.loop.timers {
		if timer.id == id && timer.post.window == host.id {
			ordered_remove(&host.loop.timers, i)
			if timer.post.dispose != nil { timer.post.dispose(timer.post.data) }
			return true
		}
	}
	return false
}

@(private)
discard_surface_timers :: proc(loop: ^Surface_Loop, window: core.Window_ID) {
	for i := 0; i < len(loop.timers); {
		if loop.timers[i].post.window != window {
			i += 1
			continue
		}
		timer := loop.timers[i]
		ordered_remove(&loop.timers, i)
		if timer.post.dispose != nil { timer.post.dispose(timer.post.data) }
		// Disposal can cancel another timer and change its index.
		i = 0
	}
}

@(private)
earliest_surface_timer :: proc(loop: ^Surface_Loop) -> int {
	if len(loop.timers) == 0 { return -1 }
	earliest := 0
	for timer, i in loop.timers {
		if timer.due_ns < loop.timers[earliest].due_ns { earliest = i }
	}
	return earliest
}

@(private)
drain_surface_timer :: proc(loop: ^Surface_Loop) {
	i := earliest_surface_timer(loop)
	if i < 0 || loop.timers[i].due_ns > sdl.GetTicksNS() { return }
	timer := loop.timers[i]
	ordered_remove(&loop.timers, i)
	post := timer.post
	if host := find_surface(loop, post.window); host != nil { post.task(host, post.data) }
	if post.dispose != nil { post.dispose(post.data) }
}

@(private)
surface_timer_timeout :: proc(loop: ^Surface_Loop) -> i32 {
	i := earliest_surface_timer(loop)
	if i < 0 { return -1 }
	now := sdl.GetTicksNS()
	due := loop.timers[i].due_ns
	if due <= now { return 0 }
	ms := u64(time.Millisecond)
	remaining := min(due - now, u64(max(i32)) * ms)
	return i32((remaining + ms - 1) / ms)
}
