package cnc_state

Actor_ID :: distinct u64
Subscription :: distinct u64

// Each runtime is driven from one event loop. Bring worker results back to that
// loop before calling send. Keep the runtime alive until workers drop their refs.
Runtime :: struct {
	next_id: Actor_ID,
	entries: map[Actor_ID]Entry,
}

Entry :: struct {
	parent: Actor_ID,
	event_type: typeid,
	owner: rawptr,
	post: proc(owner, event: rawptr),
	detach: proc(owner: rawptr),
}

Ref :: struct($Event: typeid) {
	runtime: ^Runtime,
	id: Actor_ID,
}

Machine :: struct($Snapshot, $Event, $Command: typeid) {
	transition: proc(snapshot: Snapshot, event: Event) -> (Snapshot, Maybe(Command)),
	execute: proc(user: rawptr, destination: Ref(Event), command: Command),
	user: rawptr,
}

Observer :: struct($Snapshot, $Event: typeid) {
	id: Subscription,
	notify: proc(user: rawptr, event: Event, before, after: Snapshot),
	user: rawptr,
}

Actor :: struct($Snapshot, $Event, $Command: typeid) {
	ref: Ref(Event),
	snapshot: Snapshot,
	machine: Machine(Snapshot, Event, Command),
	pending: [dynamic]Event,
	observers: [dynamic]Observer(Snapshot, Event),
	next_subscription: Subscription,
	draining: bool,
}

// A started actor and its runtime must stay at the same address until stopped.
// Snapshots, events, and commands are passed by value. Their referenced data,
// if any, is owned by the caller.
start :: proc(runtime: ^Runtime, actor: ^Actor($S, $E, $C), initial: S,
	machine: Machine(S, E, C), parent := Actor_ID(0)) -> Ref(E) {
	if runtime == nil || actor == nil || actor.ref.id != 0 || actor.draining ||
	   machine.transition == nil || runtime.next_id == max(Actor_ID) {
		return {}
	}
	if parent != 0 {
		if _, exists := runtime.entries[parent]; !exists { return {} }
	}
	if runtime.entries == nil { runtime.entries = make(map[Actor_ID]Entry) }
	runtime.next_id += 1
	id := runtime.next_id
	entry := Entry{
		parent = parent, event_type = typeid_of(E), owner = actor,
		post = proc(owner, data: rawptr) {
			enqueue(cast(^Actor(S, E, C))owner, (cast(^E)data)^)
		},
		detach = proc(owner: rawptr) {
			current := cast(^Actor(S, E, C))owner
			current.ref = {}
			delete(current.pending)
			delete(current.observers)
			current.pending = nil
			current.observers = nil
		},
	}
	runtime.entries[id] = entry
	actor.ref = {runtime, id}
	actor.snapshot = initial
	actor.machine = machine
	return actor.ref
}

// Handles contain an identity rather than an actor pointer. A late worker reply
// therefore cannot touch the storage of a stopped actor or its replacement.
send :: proc(ref: Ref($E), event: E) -> bool {
	if ref.runtime == nil || ref.id == 0 { return false }
	entry, exists := ref.runtime.entries[ref.id]
	if !exists || entry.event_type != typeid_of(E) { return false }
	payload := event
	entry.post(entry.owner, &payload)
	return true
}

stop :: proc(runtime: ^Runtime, id: Actor_ID) {
	entry, exists := runtime.entries[id]
	if !exists { return }
	delete_key(&runtime.entries, id)
	entry.detach(entry.owner)
	for {
		child: Actor_ID
		for candidate, value in runtime.entries {
			if value.parent == id {
				child = candidate
				break
			}
		}
		if child == 0 { break }
		stop(runtime, child)
	}
}

shutdown :: proc(runtime: ^Runtime) {
	for len(runtime.entries) > 0 {
		id: Actor_ID
		for candidate, _ in runtime.entries {
			id = candidate
			break
		}
		stop(runtime, id)
	}
	delete(runtime.entries)
	runtime.entries = nil
}

subscribe :: proc(actor: ^Actor($S, $E, $C), notify: proc(rawptr, E, S, S),
	user: rawptr = nil) -> Subscription {
	if actor.ref.id == 0 || notify == nil || actor.next_subscription == max(Subscription) { return 0 }
	actor.next_subscription += 1
	id := actor.next_subscription
	append(&actor.observers, Observer(S, E){id, notify, user})
	return id
}

unsubscribe :: proc(actor: ^Actor($S, $E, $C), id: Subscription) {
	for &observer in actor.observers {
		if observer.id == id {
			observer.notify = nil
			return
		}
	}
}

@(private)
enqueue :: proc(actor: ^Actor($S, $E, $C), event: E) {
	append(&actor.pending, event)
	if actor.draining { return }
	actor.draining = true
	defer actor.draining = false

	ref := actor.ref
	for i := 0; i < len(actor.pending); i += 1 {
		event := actor.pending[i]
		before := actor.snapshot
		after, command := actor.machine.transition(before, event)
		actor.snapshot = after
		count := len(actor.observers)
		for j := 0; j < count; j += 1 {
			observer := actor.observers[j]
			if observer.notify != nil { observer.notify(observer.user, event, before, after) }
			if actor.ref.id != ref.id { return }
		}
		if action, requested := command.?; requested && actor.machine.execute != nil {
			actor.machine.execute(actor.machine.user, ref, action)
			if actor.ref.id != ref.id { return }
		}
	}
	clear(&actor.pending)
	// Keep indexes stable during notification, then drop unsubscribed entries.
	write := 0
	for observer in actor.observers {
		if observer.notify != nil {
			actor.observers[write] = observer
			write += 1
		}
	}
	resize(&actor.observers, write)
}
