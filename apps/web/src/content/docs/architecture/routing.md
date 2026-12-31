---
title: Typed Routing
description: Use cnc_router for typed page stacks, guards, browser history and deep links in Odin.
---

The starter uses `cnc_state` for navigation. Run `cnc add router` in the
project root before importing `cnc:cnc_router`. This installs source files
without changing your view or actor. The MCP tool `get_router_example`
accepts `{}` and returns both files for a complete routing example.

Use `cnc packages` to list versions. `cnc update router` applies the version
bundled with the CLI. Remove imports before running `cnc remove router`.
`cnc install` detects optional packages from `cnc:` imports under `apps/`
and `packages/` and restores locked files available in the CLI.

The [router example](#complete-example)
uses the same actor that drives the view. Each destination
has a payload type. Use a union to list the destinations in your app.

```odin
import router "cnc:cnc_router"

Home :: struct {}
User :: struct { id: int, edit: bool }
Page :: union { Home, User }
Navigate :: router.Action(Page)
History :: router.Stack(Page, 16)

example :: proc() {
    pages: History
    router.go(&pages, Home{})
    router.push(&pages, User{id = 42, edit = true})
    router.replace(&pages, User{id = 42})
    router.pop(&pages)
}
```

Odin checks the destination and field types. For example, passing
`User{id = "42"}` or a raw URL to `push` fails to compile. Omitted fields
get their zero values. Check required values such as positive IDs in a
guard. Use an exhaustive type switch on `router.current(pages)` to render
the active destination.

## Actor messages

In a CNC view, send a value such as `Navigate{.Push, User{id = 42}}` or
`Navigate{kind = .Pop}`. In the update procedure, copy the snapshot and
call `router.apply(&after.pages, message, guard)`. The optional guard
receives the proposed destination, including on pop. Return the original
page and true to allow it, another page and true to redirect once, or
false to cancel. A guard can close access to a page in the UI. Enforce
access to the data separately on the server.

| Operation | Result |
| --- | --- |
| Go | Reset the stack to a single destination |
| Push | Append a page if capacity remains |
| Replace | Overwrite the top page |
| Pop | Remove the current page if a parent exists |
| go_branch | Install a complete parent-to-child stack atomically |

All operations return a boolean. Failed operations leave the stack unchanged.
Initialize with `go` before calling `current`. For nested links, call
`router.go_branch(&pages, {Home{}, User{id = 42}})` so pop returns home.
Keep a separate stack per tab if each tab needs independent history.
Stack capacity is a compile-time choice. Keep payloads small and own any
referenced data for the lifetime of all snapshots.

## URLs and browser history

Define an ordered array of `router.Route(Page)` entries. Each entry pairs
a pattern such as `/users/:id` with a decoder returning `(Page, bool)`.
Call `router.resolve(routes[:], url)` with a root-relative location.
The first matching path owns validation. Put literal paths before dynamic
ones. Empty segments, trailing slashes except for the root, malformed
percent escapes and invalid UTF-8 are rejected.

Read parameters with `router.param(m, "id")` and `router.query(m, "mode")`.
The first occurrence of a query key wins. A plus sign is literal. Use
`router.escape` for each dynamic URL component. Matched input is borrowed
and decoded strings may use temporary memory. Parse values or copy text
into application-owned storage before saving it.

Set both `Application.route` and `Application.location` to enable web hash
routing. The former decodes a location into an actor message and the latter
serializes the snapshot. Keep these two functions in sync. Open
`#/notes/42?mode=edit` in the router example to try a deep link. The web host
reads up to 8192 bytes on startup and hash changes, including Back and
Forward. Rejected input restores the current canonical URL. Changed
locations create browser history entries unless `replace_history(message)`
returns true. Browser history stores URLs only. The example rebuilds a
single-page stack on browser navigation. Use a branch in your update
procedure to reconstruct parents when necessary.

Desktop apps can call the same decoder with a supplied path. Registering
OS-level links and passing them to the actor is up to the host.

## Complete example

After `cnc add router`, try these files in a fresh project. Run
`cnc platform add web` and `cnc dev --target web`, then open
`http://127.0.0.1:8080/#/notes/42?mode=edit`.

### `apps/app/workspace/navigation.odin`

```odin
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
```

### `apps/app/main.odin`

```odin
package main

import router "cnc:cnc_router"
import model "workspace"
import app "cnc:cnc_app"
import core "cnc:cnc_core"

PROJECT_TITLE :: "CNC Workspace"

Context :: app.Build_Context(model.Navigate)
Widget :: app.Widget(model.Navigate)

main :: proc() {
	ok := app.run(app.Application(model.Snapshot, model.Navigate, model.Command){
		title = PROJECT_TITLE,
		preset = .Sidebar_To_Top,
		initial = model.initial(),
		route = model.route, location = model.location,
		reload_valid = model.valid_snapshot,
		replace_history = proc(msg: model.Navigate) -> bool { return msg.kind == .Replace },
		update = model.transition,
		view = workspace,
	})
	if !ok { panic("Could not start CNC") }
}

workspace :: proc(snapshot: model.Snapshot, ctx: ^Context) -> Widget {
	theme := ctx.theme
	page := router.current(snapshot)
	overview := page == model.Overview{}
	title := "Overview" if overview else "Notes"
	message := "Edit the app to add your first view." if overview else
		"This view changes when the actor receives a navigation event."

	switch dest in page {
	case model.Overview:
	case model.Notes:
		if dest.archived { message = "Archived notes" }
	case model.Note:
		message = model.location(snapshot)
	}

	body := app.column(ctx, {
		app.text(ctx, title, size = theme.text.title),
		app.text(ctx, message, wrap = true, color = theme.colors.muted),
	}, gap = theme.space.md, padding = core.inset(theme.space.lg), align = .Stretch)

	nav := app.column(ctx, {
		app.button(ctx, "Overview", model.Navigate{.Go, model.Overview{}}, selected = overview, close_drawer = true),
		app.button(ctx, "Notes", model.Navigate{.Go, model.Notes{}}, selected = !overview, close_drawer = true),
	}, gap = theme.space.xs, padding = core.inset(theme.space.md), align = .Stretch)

	status := app.padding(ctx, theme.space.xs,
		app.text(ctx, "CNC starter", size = theme.text.caption, color = theme.colors.muted))
	return app.scaffold(ctx, body,
		top = app.text(ctx, PROJECT_TITLE),
		navigation = app.surface(nav, theme.colors.sidebar),
		status = app.surface(status, theme.colors.surface))
}
```
