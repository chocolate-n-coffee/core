package cnc_app

import "core:testing"
import "core:time"
import state "cnc:cnc_state"
import ui "cnc:cnc_ui"

when #config(CNC_APP_SMOKE, false) {
	Smoke_Message :: union {string, int, bool}
	Smoke_Command :: enum { Paint_Result, Send_Timer }
	Smoke_State :: struct { text_ok, result_ok, timer_ok: bool }
	Smoke_Probe :: struct {
		host: ^ui.Surface,
		sent_tab, sent_text, text_input_active, result_ok, reused: bool,
	}

	@(test)
	native_app_delivers_typed_text_worker_and_timer_events :: proc(t: ^testing.T) {
		probe: Smoke_Probe
		ok := run(Application(Smoke_State, Smoke_Message, Smoke_Command){
			title = "CNC application smoke test", width = 460, height = 360, user = &probe,
			update = proc(before: Smoke_State, message: Smoke_Message) -> (Smoke_State, Maybe(Smoke_Command)) {
				after := before
				switch value in message {
				case string:
					after.text_ok = value == "Café"
					return after, Smoke_Command.Paint_Result
				case int:
					after.result_ok = value == 42
					return after, Smoke_Command.Send_Timer
				case bool: after.timer_ok = value
				}
				return after, nil
			},
			view = proc(snapshot: Smoke_State, ctx: ^Build_Context(Smoke_Message)) -> Widget(Smoke_Message) {
				field := text_field(ctx, "Café" if snapshot.text_ok else "", proc(value: string) -> Smoke_Message { return value })
				status := retained(ctx, 1, {u64(snapshot.timer_ok)}, snapshot.timer_ok,
					proc(done: bool, c: ^Build_Context(Smoke_Message)) -> Widget(Smoke_Message) {
						return column(c, {text(c, "Finished" if done else "Waiting")})
					})
				return column(ctx, {field, status})
			},
			inspect_frame = proc(user: rawptr, profile: Frame_Profile, nodes: []Semantic_Node) {
				probe := cast(^Smoke_Probe)user
				probe.reused ||= profile.layout_reused > 0 && profile.paint_reused > 0
				// Drive input from observed layout and focus, independent of startup time.
				if !probe.sent_tab {
					probe.sent_tab = true
					ui.test_key(probe.host,.Tab)
				} else if !probe.sent_text {
					for node in nodes {
						if node.kind != .Text_Field || !node.focused { continue }
						probe.sent_text = true
						_ = ui.schedule_surface_timer(probe.host, 0, proc(host: ^ui.Surface, data: rawptr) {
							(cast(^Smoke_Probe)data).text_input_active = ui.test_text(host)
						}, user)
						break
					}
				}
			},
			ready = proc(user: rawptr, host: ^ui.Surface, actor: ^state.Actor(Smoke_State, Smoke_Message, Smoke_Command)) {
				_ = state.subscribe(actor, proc(user: rawptr, _: Smoke_Message, before, after: Smoke_State) {
					probe := cast(^Smoke_Probe)user
					if after.timer_ok {
						probe.result_ok = after.text_ok && after.result_ok
						ui.close_surface(probe.host)
					}
				}, user)
				(cast(^Smoke_Probe)user).host = host
				_ = ui.schedule_surface_timer(host, 2 * time.Second, proc(host: ^ui.Surface, _: rawptr) { ui.close_surface(host) })
			},
			effect = proc(_: rawptr, host: ^ui.Surface, ref: state.Ref(Smoke_Message), command: Smoke_Command) {
				switch command {
				case .Paint_Result:
					_ = worker(host, ref, 29, proc(value: int) -> Maybe(Smoke_Message) { return Smoke_Message(value + 13) })
				case .Send_Timer:
					_ = send_after(host, time.Millisecond, ref, Smoke_Message(true))
				}
			},
		})
		testing.expect(t, ok)
		testing.expect(t, probe.text_input_active)
		testing.expect(t, probe.result_ok)
		testing.expect(t, probe.reused)
	}
}
