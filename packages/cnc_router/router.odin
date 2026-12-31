package cnc_router

// Value storage keeps previous actor snapshots independent. Referenced data in
// T belongs to the application and must outlive all snapshots using it.
Stack :: struct($T: typeid, $N: int) {
	pages: [N]T,
	count: int,
}

Kind :: enum { Go, Push, Replace, Pop }
Action :: struct($T: typeid) {
	kind: Kind,
	target: T,
}

current :: proc(s: Stack($T, $N)) -> T {
	assert(s.count > 0 && s.count <= N)
	return s.pages[s.count-1]
}

can_pop :: proc(s: Stack($T, $N)) -> bool {
	return s.count > 1
}

// A guard returns the approved destination (possibly redirected), or false
// to cancel. It runs once, including on back navigation.
apply :: proc(s: ^Stack($T, $N), action: Action(T),
	guard: proc(T) -> (T, bool) = nil) -> bool {
	if s.count < 0 || s.count > N || N == 0 { return false }
	target := action.target
	next := s.count
	switch action.kind {
	case .Go: next = 1
	case .Push:
		if next == N { return false }
		next += 1
	case .Replace:
		if next == 0 { return false }
	case .Pop:
		if next <= 1 { return false }
		next -= 1
		target = s.pages[next-1]
	}
	if guard != nil {
		approved, ok := guard(target)
		if !ok { return false }
		target = approved
	}
	for i in next..<s.count { s.pages[i] = {} }
	s.pages[next-1] = target
	s.count = next
	return true
}

go :: proc(s: ^Stack($T, $N), target: T) -> bool {
	return apply(s, {.Go, target})
}

push :: proc(s: ^Stack($T, $N), target: T) -> bool {
	return apply(s, {.Push, target})
}

replace :: proc(s: ^Stack($T, $N), target: T) -> bool {
	return apply(s, {.Replace, target})
}

pop :: proc(s: ^Stack($T, $N)) -> bool {
	return apply(s, {kind = .Pop})
}

// Set the entire parent-to-child chain for a nested deep link. A rejected
// page leaves the old stack intact.
go_branch :: proc(s: ^Stack($T, $N), pages: []T,
	guard: proc(T) -> (T, bool) = nil) -> bool {
	if len(pages) == 0 || len(pages) > N { return false }
	next: Stack(T, N)
	for page in pages {
		if !apply(&next, {.Push, page}, guard) { return false }
	}
	s^ = next
	return true
}
