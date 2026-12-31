# Typed routing with cnc_router

The starter uses `cnc_state` for navigation. Run `cnc add router` in the
project root before importing `cnc:cnc_router`. This installs source files
without changing your view or actor. The MCP tool `get_router_example`
accepts `{}` and returns both files for a complete routing example.

Use `cnc packages` to list versions. `cnc update router` applies the version
bundled with the CLI. Remove imports before running `cnc remove router`.
`cnc install` detects optional packages from `cnc:` imports under `apps/`
and `packages/` and restores locked files available in the CLI.

The [router example](../apps/cli/router_example/workspace/navigation.odin)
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
