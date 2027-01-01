package rendering

// One main-thread schedule per surface. The drawable worker owns no host state.
Phase :: enum { Ready, Pacing, Acquiring }
Schedule :: struct {
	dirty, closing, promoted, occluded: bool,
	phase: Phase,
	next_frame_ns, wake_ns: u64,
	fallback, expensive_frame: bool,
	policy: Policy,
}

visibility :: proc(s:^Schedule, visible:bool) -> bool {
	if s.closing || s.occluded == !visible { return false }
	s.occluded = !visible
	if visible {
		s.dirty = true
	} else {
		s.phase = .Ready
		s.next_frame_ns, s.wake_ns = 0, 0
		s.fallback = false
	}
	return true
}

Action :: enum { Sleep, Prefetch, Begin }
poll :: proc(s:^Schedule, now:u64) -> Action {
	if s.closing || !s.dirty || s.occluded { return .Sleep }
	if s.phase != .Acquiring && now < s.next_frame_ns {
		if s.phase == .Pacing { return .Sleep }
		s.phase, s.wake_ns = .Pacing, s.next_frame_ns
		return .Prefetch
	}
	s.dirty = false
	return .Begin
}

allow_snapshot :: proc(s:^Schedule, now:u64) -> bool {
	return s.fallback || (s.phase == .Acquiring && now >= s.wake_ns)
}

// Repeated wakes must neither extend the timeout nor defer input twice.
pending :: proc(s:^Schedule, now,period:u64) -> bool {
	defer_input := s.phase == .Ready
	if s.phase != .Acquiring {
		s.wake_ns = now + (4 if s.expensive_frame else 2)*period
	}
	s.phase, s.dirty, s.promoted = .Acquiring, true, true
	return defer_input
}

resume :: proc(s:^Schedule) -> bool {
	deferred := s.phase != .Ready
	s.phase, s.wake_ns = .Ready, 0
	return deferred
}

acquired :: proc(s:^Schedule, now,period:u64, metal:bool) -> bool {
	s.fallback = s.promoted && !metal
	s.promoted ||= metal
	if s.promoted {
		start := s.next_frame_ns
		if start == 0 || now > start+period/4 { start = now }
		s.next_frame_ns = start+period
	}
	return resume(s)
}
