#+build !js
package cnc_router

import "core:testing"

Home :: struct {}
Login :: struct {}
Detail :: struct { id: int }
Page :: union { Home, Login, Detail }
Pages :: Stack(Page, 3)

@(test)
navigation :: proc(t: ^testing.T) {
	s: Pages
	testing.expect(t, !pop(&s) && !replace(&s, Home{}))
	testing.expect(t, go(&s, Home{}) && !can_pop(s))
	before := s
	testing.expect(t, push(&s, Detail{42}) && can_pop(s))
	testing.expect(t, current(before) == Home{} && before.count == 1)
	testing.expect(t, replace(&s, Detail{43}) && s.count == 2)
	testing.expect(t, push(&s, Login{}) && !push(&s, Detail{44}))
	testing.expect(t, current(s) == Login{} && pop(&s))
	testing.expect(t, current(s) == Detail{43} && s.pages[2] == nil)
	testing.expect(t, go(&s, Home{}) && !pop(&s) && s.pages[1] == nil)
}

protect :: proc(page: Page) -> (Page, bool) {
	if detail, ok := page.(Detail); ok {
		if detail.id < 1 { return nil, false }
		return Login{}, true
	}
	return page, true
}

@(test)
branches_and_guards :: proc(t: ^testing.T) {
	s: Pages
	testing.expect(t, go_branch(&s, {Home{}, Detail{1}, Detail{2}}))
	testing.expect(t, !go_branch(&s, {Home{}, Detail{-1}}, protect))
	testing.expect(t, !go_branch(&s, {}))
	testing.expect(t, !go_branch(&s, {Home{}, Home{}, Home{}, Home{}}))
	testing.expect(t, current(s) == Detail{2} && s.count == 3)
	testing.expect(t, apply(&s, {kind = .Pop}, protect) && current(s) == Login{})
	testing.expect(t, pop(&s) && current(s) == Home{})
	testing.expect(t, apply(&s, {.Push, Detail{2}}, protect) && current(s) == Login{})
}

@(test)
links :: proc(t: ^testing.T) {
	routes := [?]Route(Page){
		{"/", proc(_: Match) -> (Page, bool) { return Home{}, true }},
		{"/team/:team/users/:name", proc(m: Match) -> (Page, bool) {
			team, _ := param(m, "team")
			name, _ := param(m, "name")
			q, _ := query(m, "q")
			_, missing := query(m, "absent")
			return Detail{5}, team == "a/b" && name == "kopi ☕" && q == "a&b=c+" && !missing
		}},
	}
	home, ok := resolve(routes[:], "/")
	testing.expect(t, ok && home == Home{})
	testing.expect(t, escape("kopi ☕") == "kopi%20%E2%98%95")
	page, found := resolve(routes[:], "/team/a%2fb/users/kopi%20%E2%98%95?x=y&q=a%26b%3Dc%2B")
	testing.expect(t, found && page == Detail{5})
	for bad in ([]string{"", "x", "//", "/unknown", "/team/x/users/", "/?q=%", "/?q=%ff", "/?q=%0z", "/#a"}) {
		_, accepted := resolve(routes[:], bad)
		testing.expectf(t, !accepted, "unexpected match %s", bad)
	}
}
