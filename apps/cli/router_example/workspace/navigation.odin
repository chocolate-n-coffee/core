package workspace

import "core:fmt"
import "core:strconv"
import router "cnc:cnc_router"

Overview :: struct {}
Notes :: struct { archived: bool }
Note :: struct { id: int, edit: bool }
Page :: union { Overview, Notes, Note }
Navigate :: router.Action(Page)
Command :: enum { None }
Snapshot :: router.Stack(Page, 8)

initial :: proc() -> Snapshot {
	s: Snapshot
	router.go(&s, Overview{})
	return s
}

transition :: proc(before: Snapshot, message: Navigate) -> (Snapshot, Maybe(Command)) {
	after := before
	router.apply(&after, message, validate)
	return after, nil
}

validate :: proc(page: Page) -> (Page, bool) {
	if note, ok := page.(Note); ok { return page, note.id > 0 }
	return page, page != nil
}

valid_snapshot :: proc(s: Snapshot) -> bool {
	if s.count <= 0 || s.count > len(s.pages) { return false }
	for i in 0..<s.count {
		if _, ok := validate(s.pages[i]); !ok { return false }
	}
	return true
}

routes := [?]router.Route(Page){
	{"/", proc(_: router.Match) -> (Page, bool) { return Overview{}, true }},
	{"/notes", proc(m: router.Match) -> (Page, bool) {
		filter, found := router.query(m, "filter")
		return Notes{archived = found}, !found || filter == "archived"
	}},
	{"/notes/:id", decode_note},
}

decode_note :: proc(m: router.Match) -> (Page, bool) {
	raw, _ := router.param(m, "id")
	for c in raw { if c < '0' || c > '9' { return nil, false } }
	id, ok := strconv.parse_int(raw, 10)
	if !ok || id <= 0 { return nil, false }
	mode, found := router.query(m, "mode")
	if found && mode != "edit" { return nil, false }
	return Note{id, found}, true
}

route :: proc(url: string) -> (Navigate, bool) {
	page, ok := router.resolve(routes[:], url)
	return {.Go, page}, ok
}

location :: proc(s: Snapshot) -> string {
	switch page in router.current(s) {
	case Overview: return "/"
	case Notes: return "/notes?filter=archived" if page.archived else "/notes"
	case Note:
		return fmt.tprintf("/notes/%d%s", page.id, "?mode=edit" if page.edit else "")
	}
	return "/"
}
