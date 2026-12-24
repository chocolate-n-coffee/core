#+build !js
package cnc_state

import "core:testing"

Event :: enum { Add, Double, Guarded, Start_Effect, Start_Immediate, Reply }
Command :: enum { Immediate, Deferred }

transition :: proc(value: int, event: Event) -> (int, Maybe(Command)) {
	switch event {
	case .Add: return value + 1, nil
	case .Double: return value * 2, nil
	case .Guarded: return value, nil
	case .Start_Effect: return value, Command.Deferred
	case .Start_Immediate: return value, Command.Immediate
	case .Reply: return value + 100, nil
	}
	return value, nil
}

Probe :: struct {
	order: [dynamic]Event,
	ref, late: Ref(Event),
}

remember :: proc(user: rawptr, event: Event, before, after: int) {
	p := cast(^Probe)user
	append(&p.order, event)
	if event == .Add { _ = send(p.ref, Event.Double) }
}

execute :: proc(user: rawptr, ref: Ref(Event), command: Command) {
	p := cast(^Probe)user
	if command == .Deferred { p.late = ref }
	if command == .Immediate { _ = send(ref, Event.Reply) }
}

@(test)
queues_reentrant_sends_and_observes_guards :: proc(t: ^testing.T) {
	runtime: Runtime
	defer shutdown(&runtime)
	probe: Probe
	defer delete(probe.order)
	actor: Actor(int, Event, Command)
	probe.ref = start(&runtime, &actor, 3, {transition, execute, &probe})
	sub := subscribe(&actor, remember, &probe)
	testing.expect(t, sub != 0 && send(probe.ref, Event.Add))
	testing.expect(t, actor.snapshot == 8)
	testing.expect(t, len(probe.order) == 2 && probe.order[0] == .Add && probe.order[1] == .Double)
	testing.expect(t, send(probe.ref, Event.Guarded) && actor.snapshot == 8)
	testing.expect(t, len(probe.order) == 3)
	unsubscribe(&actor, sub)
	_ = send(probe.ref, Event.Add)
	testing.expect(t, actor.snapshot == 9 && len(probe.order) == 3)
	_ = subscribe(&actor, remember, &probe)
	testing.expect(t, send(probe.ref, Event.Start_Immediate) && actor.snapshot == 109)
	testing.expect(t, len(probe.order) == 5 && probe.order[3] == .Start_Immediate && probe.order[4] == .Reply)
}

@(test)
stops_descendants_and_rejects_late_replies :: proc(t: ^testing.T) {
	runtime: Runtime
	defer shutdown(&runtime)
	probe: Probe
	parent, child, sibling: Actor(int, Event, Command)
	root := start(&runtime, &parent, 1, {transition, nil, nil})
	ref := start(&runtime, &child, 5, {transition, execute, &probe}, root.id)
	independent := start(&runtime, &sibling, 7, {transition, nil, nil})
	testing.expect(t, send(ref, Event.Start_Effect) && probe.late.id == ref.id)
	stop(&runtime, root.id)
	testing.expect(t, !send(root, Event.Add) && !send(ref, Event.Reply))
	new := start(&runtime, &child, 20, {transition, nil, nil})
	testing.expect(t, new.id != ref.id && !send(probe.late, Event.Reply))
	testing.expect(t, child.snapshot == 20)
	testing.expect(t, send(independent, Event.Add) && sibling.snapshot == 8)
}
