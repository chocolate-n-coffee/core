package cnc_app

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import app "cnc:application"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"
import ui "cnc:cnc_ui"

// Replays a sequence in an isolated actor. No native callbacks or effects run.
preview :: proc(spec: Application($S,$M,$C), steps: []string) -> bool {
	target: ui.Offscreen
	profiling :: #config(CNC_RASTER_BENCH, false)
	width :: 896 when profiling else 1080
	height :: 640 when profiling else 720
	if !ui.init_offscreen(&target, width, height, spec.secondary_font) { return false }
	defer ui.destroy_offscreen(&target)
	rt: state.Runtime
	defer state.shutdown(&rt)
	actor: state.Actor(S,M,C)
	ref := state.start(&rt, &actor, spec.initial, {transition = spec.update})
	if ref.id == 0 { return false }
	session: app.Session(M)
	canvas := ui.desktop_canvas()
	ui.bind_canvas(&canvas, &target.canvas)
	app.init_session(&session, ref, spec.preset, canvas, {
		set_text_input = proc(_: ^app.Services, _: bool) -> bool { return true },
		set_text_area = proc(_: ^app.Services, _: core.Rect) -> bool { return true },
	})
	defer app.destroy_session(&session)
	tokens := theme.resolve(spec.mode, false)
	if custom, ok := (spec.dark if spec.mode == .Dark else spec.light).?; ok { tokens = custom }
	session.clock.reduced_motion = spec.reduced_motion
	for i := 0; i <= len(steps); i += 1 {
		app.draw_session(&session, actor.snapshot, spec.view, tokens, {0,0,width,height}, header=spec.unified_titlebar)
		when profiling {
			commands := ui.canvas_batch_count(&target.canvas)
			start := ui.ticks_ns()
			if !ui.present_offscreen(&target) { return false }
			fmt.eprintf("snapshot %d %d\n",commands,ui.ticks_ns()-start)
		} else {
			if !ui.present_offscreen(&target) { return false }
		}
		if i == len(steps) { break }
		step := steps[i]
		switch {
		case strings.has_prefix(step, "advance="):
			ms, ok := strconv.parse_u64(step[8:])
			if !ok || ms > max(u64)-session.clock.now_ms { return false }
			session.clock.now_ms += ms
		case step == "screenshot":
			if !ui.save_offscreen(&target, "build/preview.png") { return false }
		case: if err := dispatch_step(&session,step); err!="" { fmt.eprintln(err); return false }
		}
	}
	report := struct {
		clock: Clock,
		profile: Frame_Profile,
		nodes: []Semantic_Node,
		snapshot: string,
	}{session.clock, session.profile, app.inspect(&session), fmt.tprintf("%v", actor.snapshot)}
	data, err := json.marshal(report)
	if err != nil { return false }
	defer delete(data)
	fmt.println(string(data))
	return true
}

// The overlay is painted after the scene and never participates in hit testing.
@(private)
debug_overlay :: proc(desktop: ^Desktop($S,$M,$C), canvas: ^ui.Canvas, viewport: core.Rect) {
	session := &desktop.session
	p := session.profile
	c := &session.canvas
	alloc := session.frame.allocator
	nodes := app.inspect(session)
	detail := "Hover a widget to inspect its bounds"
	for node in nodes {
		if !core.contains(node.clip, desktop.pointer_x, desktop.pointer_y) { continue }
		detail = fmt.aprintf("%v  %s  %.0f × %.0f  %s",node.kind,node.label,
			node.bounds.w,node.bounds.h,node.source,allocator=alloc)
	}
	for node in nodes {
		if node.actionable { c->stroke_rect(node.clip,1,{42,180,230,190}) }
	}
	health := stats(&desktop.scheduler)
	metrics := fmt.aprintf("F12    %d nodes    %d controls    %d batches    layout %d µs    paint %d µs    retained %d/%d    reused layout %d paint %d    p99 %d µs    slow %d/%d",
		p.nodes,p.controls,ui.canvas_batch_count(canvas),i64(p.layout_ns)/1000,i64(p.paint_ns)/1000,
		p.retained_hits,p.retained_misses,p.layout_reused,p.paint_reused,health.p99_ns/1000,health.over_budget,health.samples,allocator=alloc)
	y := max(0,viewport.h-78)
	c->fill({0,y,viewport.w,78},{15,22,32,246})
	c->text(metrics,12,y+6,14,{232,240,253,255},viewport.w-24)
	c->text(detail,12,y+29,14,{130,201,255,255},viewport.w-24)
	c->text(fmt.aprintf("%v",desktop.actor.snapshot,allocator=alloc),12,y+52,13,{169,225,183,255},viewport.w-24)
}
