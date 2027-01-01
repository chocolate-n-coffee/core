package cnc_app

import "core:os"

import application "cnc:application"
import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"
import ui "cnc:cnc_ui"

Panel :: struct($S,$M: typeid) {
	title: cstring,
	detached: proc(S) -> bool,
	view: proc(S,^Build_Context(M)) -> Widget(M),
	dock: M,
	inspect_frame: proc(rawptr, Frame_Profile, []Semantic_Node),
}

Application :: struct($S, $M, $C: typeid) {
	title: cstring,
	secondary_font: []byte,
	minimum: core.Size,
	width, height: i32,
	initial: S,
	// Optional web hash routing. Decode must not retain the borrowed URL.
	route: proc(string) -> (M, bool),
	location: proc(S) -> string,
	replace_history: proc(M) -> bool,
	update: proc(S, M) -> (S, Maybe(C)),
	view: proc(S, ^Build_Context(M)) -> Widget(M),
	unified_titlebar: proc(S, ^Build_Context(M)) -> Widget(M),
	user: rawptr,
	effect: proc(rawptr, ^ui.Surface, state.Ref(M), C),
	ready: proc(rawptr, ^ui.Surface, ^state.Actor(S, M, C)),
	on_key: proc(rawptr, ^ui.Surface, state.Ref(M), ui.Native_Event) -> bool,
	native: proc(rawptr, ^ui.Surface, state.Ref(M), ui.Native_Event) -> bool,
	mode: theme.Mode,
	commands: []Command(M),
	panel: Panel(S,M),
	reduced_motion: bool,
	window_name: cstring,
	transparent_titlebar, accessibility, view_menu, tray: bool,
	animate: proc(S, Clock) -> bool,
	max_fps: int,
	reload_valid: proc(S) -> bool,
	inspect_frame: proc(rawptr, Frame_Profile, []Semantic_Node),
	light, dark: Maybe(theme.Theme),
	preset: core.Preset,
}

@(private)
Desktop :: struct($S, $M, $C: typeid) {
	app: Application(S, M, C),
	host: ^ui.Surface,
	runtime: state.Runtime,
	actor: state.Actor(S, M, C),
	session: application.Session(M),
	panel_session: application.Session(M),
	panel_host: ^ui.Surface,
	start: u64,
	pending: ui.Surface_Timer_ID,
	scheduler: Scheduler,
	live: Live,
	tray: ui.Tray,
	menu: rawptr,
	debug: bool,
	pointer_x, pointer_y: f32,
	tokens: theme.Theme,
}

run :: proc(spec: Application($S, $M, $C)) -> bool {
	if spec.update == nil || spec.view == nil { return false }
	when #config(CNC_DEV, false) {
		if len(os.args) >= 2 && os.args[1] == "--preview" { return preview(spec, os.args[2:]) }
	}
	desktop := Desktop(S, M, C){app = spec}
	when #config(CNC_DEV,false) { live_restore(&desktop) }
	defer state.shutdown(&desktop.runtime)
	machine := state.Machine(S, M, C){transition = spec.update, user = &desktop,
		execute = proc(user: rawptr, ref: state.Ref(M), command: C) {
			current := cast(^Desktop(S, M, C))user
			if current.app.effect != nil { current.app.effect(current.app.user, current.host, ref, command) }
		}}
	if state.start(&desktop.runtime, &desktop.actor, desktop.app.initial, machine).id == 0 { return false }
	application.init_session(&desktop.session, desktop.actor.ref, spec.preset, ui.desktop_canvas(), ui.desktop_services())
	defer application.destroy_session(&desktop.session)
	return ui.run_surface({
		title = spec.title, secondary_font = spec.secondary_font, minimum = spec.minimum,
		width = spec.width, height = spec.height, user = &desktop,
		animated = spec.animate != nil,
		ready = proc(user: rawptr, host: ^ui.Surface) {
			current := cast(^Desktop(S, M, C))user
			current.host = host
			spec := &current.app
			current.menu,current.tray = desktop_ready(host,spec.title,spec.window_name,
				spec.transparent_titlebar,spec.view_menu,spec.tray)
			when ODIN_OS == .Darwin {
				if spec.unified_titlebar != nil { ui.enable_unified_titlebar(host) }
			}
			current.start = ui.ticks_ms()
			when #config(CNC_DEV,false) { live_poll(current) }
			current.session.services.user = host
			if current.app.ready != nil { current.app.ready(current.app.user, host, &current.actor) }
		},
		stopping = proc(user: rawptr, host: ^ui.Surface) {
			current := cast(^Desktop(S, M, C))user
			if current.panel_host != nil { ui.close_surface(current.panel_host) }
			ui.destroy_tray(&current.tray)
			desktop_stop(current.menu)
		},
		frame = proc(user: rawptr, canvas: ^ui.Canvas, viewport: core.Rect) {
			current := cast(^Desktop(S, M, C))user
			start := ui.ticks_ns()
			ui.bind_canvas(&current.session.canvas, canvas)
			app := &current.app
			dark := app.mode == .Dark || (app.mode == .System && ui.surface_system_theme() == .Dark)
			tokens := theme.resolve(app.mode, dark)
			if custom, ok := (app.dark if dark else app.light).?; ok { tokens = custom }
			current.tokens = tokens
			current.session.clock = {ui.ticks_ms() - current.start, app.reduced_motion}
			current.session.clock.reduced_motion ||= desktop_reduced_motion()
			was_moving := current.session.sidebar.animating || current.session.sidebar.pending
			if current.session.sidebar.pending {
				hz := ui.surface_refresh_rate(current.host)
				current.session.sidebar.lead_ms = u64(1000 / clamp(hz,60,360) + 0.5)
			}
			bar: core.Size
			when ODIN_OS == .Darwin {
				if app.unified_titlebar != nil { bar = ui.titlebar_metrics(current.host) }
			}
			application.draw_session(&current.session, current.actor.snapshot, app.view, tokens, viewport,
				header=app.unified_titlebar, native_titlebar=bar)
			when ODIN_OS == .Darwin {
				if app.unified_titlebar != nil {
					frame := &current.session.frame
					if frame.modal || frame.popup_dismiss != nil {
						ui.capture_titlebar(current.host, viewport.w, current.session.titlebar_height)
					} else {
						ui.titlebar_input(current.host, current.session.titlebar_height, frame.controls[:])
					}
				}
			}
			when ODIN_OS == .Darwin {
				if was_moving {
					ui.present_interactive(canvas)
					if current.session.sidebar.animating { ui.prepare_next_frame(canvas) }
				}
			}
			if app.accessibility {
				desktop_accessibility(current.host, application.inspect(&current.session))
			}
			when #config(CNC_DEV, false) {
				if current.debug { debug_overlay(current, canvas, viewport) }
			}
			sync_panel(current)
			schedule_animation(current,start)
			when #config(CNC_DEV,false) {
				if current.live.pending!=0 {
					live_reply(current,current.live.pending,"")
					current.live.pending=0
				}
			}
			if app.inspect_frame != nil { app.inspect_frame(app.user, current.session.profile, application.inspect(&current.session)) }
		},
		input = proc(user: rawptr, event: core.Input) -> bool {
			current := cast(^Desktop(S, M, C))user
			return application.input_session(&current.session, event)
		},
		dragging_divider = proc(user: rawptr) -> bool {
			current := cast(^Desktop(S,M,C))user
			return current.app.native == nil && application.dragging_divider(&current.session)
		},
		native = proc(user: rawptr, host: ^ui.Surface, event: ui.Native_Event) -> bool {
			current := cast(^Desktop(S, M, C))user
			when #config(CNC_DEV, false) {
				if event.kind == .Key_Down && !event.repeat && event.keycode == ui.KEY_F12 {
					current.debug = !current.debug
					return true
				}
				if event.kind == .Pointer_Move && current.debug {
					current.pointer_x, current.pointer_y = event.x, event.y
					ui.request_redraw(host)
				}
			}
			if current.app.native != nil && current.app.native(current.app.user, host, current.actor.ref, event) { return true }
			if current.app.on_key != nil && (event.kind == .Key_Down || event.kind == .Key_Up) {
				if current.app.on_key(current.app.user, host, current.actor.ref, event) { return true }
			}
			if !current.session.frame.modal {
				if msg, ok := shortcut(current.app.commands, event, current.session.navigation.scene.interaction.focused).?; ok { return state.send(current.actor.ref, msg) }
			}
			return application.native_session(&current.session, event)
		},
	})
}

// A detached panel keeps its own focus and scroll session and shares the
// main actor. Closing it sends the dock message before tearing down the host.
@(private)
sync_panel :: proc(d: ^Desktop($S,$M,$C)) {
	panel := d.app.panel
	if panel.detached == nil || panel.view == nil { return }
	if !panel.detached(d.actor.snapshot) {
		if d.panel_host != nil { ui.close_surface(d.panel_host) }
		return
	}
	if d.panel_host != nil { ui.request_redraw(d.panel_host); return }
	application.init_session(&d.panel_session,d.actor.ref,d.app.preset,ui.desktop_canvas(),ui.desktop_services())
	d.panel_host = ui.open_surface(d.host,{
		title = panel.title, width = 360, height = 480, minimum = {280,300},
		user = d, secondary_font = d.app.secondary_font,
		ready = proc(user: rawptr, host: ^ui.Surface) {
			current := cast(^Desktop(S,M,C))user
			current.panel_session.services.user = host
		},
		frame = proc(user: rawptr, canvas: ^ui.Canvas, bounds: core.Rect) {
			current := cast(^Desktop(S,M,C))user
			s := &current.panel_session
			ui.bind_canvas(&s.canvas, canvas)
			s.clock = current.session.clock
			application.draw_session(s,current.actor.snapshot,current.app.panel.view,current.tokens,bounds)
			if current.app.accessibility {
				desktop_accessibility(current.panel_host,application.inspect(s))
			}
			if inspect := current.app.panel.inspect_frame; inspect != nil {
				inspect(current.app.user, s.profile, application.inspect(s))
			}
		},
		input = proc(user: rawptr, event: core.Input) -> bool {
			current := cast(^Desktop(S,M,C))user
			handled := application.input_session(&current.panel_session,event)
			if handled { ui.request_redraw(current.host) }
			return handled
		},
		dragging_divider = proc(user: rawptr) -> bool {
			current := cast(^Desktop(S,M,C))user
			return application.dragging_divider(&current.panel_session)
		},
		native = proc(user: rawptr, host: ^ui.Surface, event: ui.Native_Event) -> bool {
			current := cast(^Desktop(S,M,C))user
			if event.kind == .Close_Requested {
				_ = state.send(current.actor.ref,current.app.panel.dock)
				ui.request_redraw(current.host)
				return true
			}
			handled := application.native_session(&current.panel_session,event)
			if handled { ui.request_redraw(current.host) }
			return handled
		},
		stopping = proc(user: rawptr, _: ^ui.Surface) {
			current := cast(^Desktop(S,M,C))user
			current.panel_host = nil
			application.destroy_session(&current.panel_session)
		},
	})
	if d.panel_host == nil {
		application.destroy_session(&d.panel_session)
		_ = state.send(d.actor.ref,panel.dock)
		ui.request_redraw(d.host)
	}
}
