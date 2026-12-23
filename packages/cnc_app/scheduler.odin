package cnc_app

import "core:slice"
import "core:time"
import sdl "vendor:sdl3"
import ui "cnc:cnc_ui"

Frame_Stats :: struct {
	samples, over_budget: int,
	budget_ns, p50_ns, p95_ns, p99_ns, max_ns: u64,
}

@(private)
Scheduler :: struct {
	deadline, budget: u64,
	samples: [240]u64,
	count, cursor: int,
}

// Deadlines stay on the display cadence. Drop missed ticks instead of
// queuing catch-up frames after a slow draw.
@(private)
next_frame :: proc(s: ^Scheduler, start, now, budget: u64) -> time.Duration {
	if s.deadline == 0 || s.budget != budget { s.deadline = start; s.budget = budget }
	s.deadline += budget
	if s.deadline < now { s.deadline += ((now-s.deadline+budget-1)/budget)*budget }
	return time.Duration(s.deadline-now)
}

@(private)
record_cost :: proc(s: ^Scheduler, cost: u64) {
	s.samples[s.cursor] = cost
	s.cursor = (s.cursor+1)%len(s.samples)
	s.count = min(s.count+1,len(s.samples))
}

@(private)
stats :: proc(s: ^Scheduler) -> Frame_Stats {
	if s.count==0 { return {} }
	copy := s.samples
	data := copy[:s.count]
	slice.sort(data)
	slow := 0
	for value in data { if value > s.budget { slow += 1 } }
	return {s.count,slow,s.budget,data[(s.count*50-1)/100],data[(s.count*95-1)/100],
		data[(s.count*99-1)/100],data[s.count-1]}
}

@(private)
schedule_animation :: proc(d: ^Desktop($S,$M,$C), start: u64) {
	s := &d.scheduler
	hz: f32 = 60
	if mode := sdl.GetCurrentDisplayMode(sdl.GetDisplayForWindow(d.host.window)); mode != nil && mode.refresh_rate>0 {
		hz = mode.refresh_rate
	}
	if d.app.max_fps>0 { hz = min(hz,f32(d.app.max_fps)) }
	budget := u64(1e9/clamp(hz,1,360))
	now := sdl.GetTicksNS()
	record_cost(s,now-start)
	if d.app.animate == nil || d.session.clock.reduced_motion || !d.app.animate(d.actor.snapshot,d.session.clock) {
		if d.pending != 0 { _ = ui.cancel_surface_timer(d.host,d.pending); d.pending = 0 }
		s.deadline,s.budget = 0,budget
		return
	}
	if d.pending != 0 { return }
	delay := next_frame(s,start,now,budget)
	d.pending = ui.schedule_surface_timer(d.host,delay,
		proc(host: ^ui.Surface, data: rawptr) {
			(cast(^Desktop(S,M,C))data).pending = 0
			ui.request_redraw(host)
		}, d)
}
