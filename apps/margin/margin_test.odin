package main

import "core:testing"
import "core:time"
import state "cnc:cnc_state"
import app "cnc:cnc_app"
import ui "cnc:cnc_ui"
import core "cnc:cnc_core"

when #config(CNC_MARGIN_SMOKE, false) {
	Margin_Probe :: struct {
		chapter, notebook, restored, resized, started, opened: bool,
		host: ^ui.Surface,
	}

	@(test)
	margin_keeps_actor_state_and_restores_drawer_focus_after_resize :: proc(t: ^testing.T) {
		probe: Margin_Probe
		spec := margin_application()
		spec.user = &probe
		spec.ready = proc(user: rawptr, host: ^ui.Surface, actor: ^state.Actor(Snapshot, Message, Command)) {
			_ = state.subscribe(actor, proc(user: rawptr, _: Message, before, after: Snapshot) {
				probe := cast(^Margin_Probe)user
				if after.chapter == 0 { probe.chapter = true }
				if after.tab == .Notebook { probe.notebook = true }
				if probe.notebook && probe.resized && before.tab == .Notebook && after.tab == .Scene {
					probe.restored = true
				}
			}, user)
			(cast(^Margin_Probe)user).host = host
			_ = ui.schedule_surface_timer(host, 5 * time.Second, proc(host: ^ui.Surface, _: rawptr) {
				ui.close_surface(host)
			})
		}
		// Drive transitions from completed frames so Metal startup cannot race the resize.
		spec.inspect_frame = proc(user: rawptr, _: app.Frame_Profile, nodes: []app.Semantic_Node) {
			probe := cast(^Margin_Probe)user
			host := probe.host
			if probe.restored { ui.close_surface(host); return }
			if !probe.started {
				probe.started = true
				for key in ([6]core.Key{.Tab, .Enter, .Tab, .Tab, .Tab, .Right}) {
					ui.test_key(host, key)
				}
			} else if probe.notebook && !probe.resized {
				probe.resized = ui.test_resize(host, 610, 540)
			} else if probe.resized && !probe.opened {
				for node in nodes {
					if node.focused && node.label == "Details" {
						probe.opened = true
						ui.test_key(host, .Enter)
						ui.test_key(host, .Left)
					}
				}
			}
		}
		testing.expect(t, app.run(spec))
		testing.expect(t, probe.chapter)
		testing.expect(t, probe.notebook)
		testing.expect(t, probe.resized)
		testing.expect(t, probe.restored)
	}
}
