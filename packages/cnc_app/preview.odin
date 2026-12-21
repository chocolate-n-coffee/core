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
import sdl "vendor:sdl3"
import ui "cnc:cnc_ui"

// Replays a sequence in an isolated actor. No native callbacks or effects run.
preview :: proc(spec: Application($S,$M,$C), steps: []string) -> bool {
	image := sdl.CreateSurface(1080, 720, .RGBA8888)
	if image == nil { return false }
	defer sdl.DestroySurface(image)
	renderer := sdl.CreateSoftwareRenderer(image)
	if renderer == nil { return false }
	defer sdl.DestroyRenderer(renderer)
	backend: ui.Canvas
	if !ui.init_canvas(&backend, renderer, spec.secondary_font) { return false }
	defer ui.destroy_canvas(&backend)
	rt: state.Runtime
	defer state.shutdown(&rt)
	actor: state.Actor(S,M,C)
	ref := state.start(&rt, &actor, spec.initial, {transition = spec.update})
	if ref.id == 0 { return false }
	session: app.Session(M)
	canvas := desktop_canvas()
	canvas.user = &backend
	app.init_session(&session, ref, spec.preset, canvas, {
		set_text_input = proc(_: ^app.Services, _: bool) -> bool { return true },
		set_text_area = proc(_: ^app.Services, _: core.Rect) -> bool { return true },
	})
	defer app.destroy_session(&session)
	tokens := theme.resolve(spec.mode, false)
	if custom, ok := (spec.dark if spec.mode == .Dark else spec.light).?; ok { tokens = custom }
	session.clock.reduced_motion = spec.reduced_motion
	for i := 0; i <= len(steps); i += 1 {
		app.draw_session(&session, actor.snapshot, spec.view, tokens, {0,0,1080,720})
		sdl.RenderPresent(renderer)
		if i == len(steps) { break }
		step := steps[i]
		switch {
		case strings.has_prefix(step, "click="):
			label := step[6:]
			target: core.ID
			for n in app.inspect(&session) {
				if !n.actionable || n.label != label { continue }
				if target != 0 { fmt.eprintln("Ambiguous control",label); return false }
				target = n.id
			}
			if target == 0 || !app.click(&session,target) { fmt.eprintln("Cannot click",label); return false }
		case strings.has_prefix(step, "advance="):
			ms, ok := strconv.parse_u64(step[8:])
			if !ok || ms > max(u64)-session.clock.now_ms { return false }
			session.clock.now_ms += ms
		case strings.has_prefix(step, "type="):
			if !app.native_session(&session, {kind = .Text_Input, text = step[5:]}) { return false }
		case step == "end": _ = app.input_session(&session, {kind = .Key, key = .End})
		case step == "escape": _ = app.input_session(&session, {kind = .Key, key = .Escape})
		case step == "screenshot":
			if !sdl.SavePNG(image, "build/preview.png") { return false }
		case: fmt.eprintln("Unknown preview step", step); return false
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
	metrics := fmt.aprintf("F12    %d nodes    %d controls    %d batches    layout %d µs    paint %d µs",
		p.nodes,p.controls,len(canvas.gpu.batches),i64(p.layout_ns)/1000,i64(p.paint_ns)/1000,allocator=alloc)
	y := max(0,viewport.h-78)
	c->fill({0,y,viewport.w,78},{15,22,32,246})
	c->text(metrics,12,y+6,14,{232,240,253,255},viewport.w-24)
	c->text(detail,12,y+29,14,{130,201,255,255},viewport.w-24)
	c->text(fmt.aprintf("%v",desktop.actor.snapshot,allocator=alloc),12,y+52,13,{169,225,183,255},viewport.w-24)
}
