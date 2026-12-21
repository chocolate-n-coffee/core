package main

import "core:os"
import "reading"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

NEWSREADER :: #load("assets/Newsreader.ttf")

Message :: reading.Request
Command :: enum { None }

// Revision keys belong to the view and reset scroll offsets after a selection.
Snapshot :: struct {
	using reader: reading.Reader,
	chapter_revision, tab_revision: u64,
}

Context :: app.Build_Context(Message)
Widget :: app.Widget(Message)

main :: proc() {
	if !app.run(margin_application()) { os.exit(1) }
}

margin_application :: proc() -> app.Application(Snapshot, Message, Command) {
	light := theme.LIGHT
	light.colors.canvas = {232, 229, 220, 255}
	light.colors.surface = {250, 247, 240, 255}
	light.colors.sidebar = {239, 235, 225, 255}
	light.colors.elevated = {255, 253, 248, 255}
	light.colors.ink = {37, 45, 39, 255}
	light.colors.muted = {91, 98, 86, 255}
	light.colors.hover = {218, 231, 221, 255}
	light.colors.border = {216, 213, 201, 255}
	light.colors.focus = {49, 87, 75, 255}
	return {
		title = "Margin", secondary_font = NEWSREADER, light = light, preset = .Sidebar_To_Top,
		initial = {reader = {chapter = 1}}, view = margin_view, update = transition,
	}
}

transition :: proc(before: Snapshot, message: Message) -> (Snapshot, Maybe(Command)) {
	after := before
	reader, event := reading.select(before.reader, message, chapters[:])
	after.reader = reader
	switch _ in event {
	case reading.Chapter_Changed: after.chapter_revision += 1
	case reading.Tab_Selected: after.tab_revision += 1
	}
	return after, nil
}

margin_view :: proc(snapshot: Snapshot, ctx: ^Context) -> Widget {
	colors := ctx.theme.colors
	chapter := &chapters[snapshot.chapter]
	return app.scaffold(ctx, manuscript(ctx, chapter, core.ID(snapshot.chapter_revision + 1)),
		top = app.text(ctx, "Margin", size = 17),
		navigation = navigation(ctx, snapshot.chapter),
		inspector = inspector(ctx, chapter, snapshot),
		status = app.surface(app.column(ctx, {app.text(ctx, "Manuscript preview", size = 13, color = colors.muted)},
			padding = {12, 7, 12, 0}), colors.surface))
}

navigation :: proc(ctx: ^Context, selected: int) -> Widget {
	colors := ctx.theme.colors
	entries: [len(chapters) + 4]Widget
	entries[0] = app.text(ctx, "The Orchard Atlas", size = 22, face = .Secondary)
	entries[1] = app.text(ctx, "Novel manuscript", size = 13, color = colors.muted)
	entries[2] = {kind = .Separator, box = {height = core.fixed(1)}}
	entries[3] = app.text(ctx, "Chapters", size = 14, color = colors.focus)
	for chapter, index in chapters {
		details := app.column(ctx, {
			app.text(ctx, chapter.title, size = 16),
			app.text(ctx, chapter.words, size = 13, color = colors.muted),
		}, gap = 3)
		label := app.row(ctx, {app.text(ctx, chapter.number, size = 13, color = colors.muted), details}, gap = 9)
		entry := app.button(ctx, chapter.title, reading.Select_Chapter(index), key = core.ID(index + 1),
			variant = .Ghost, selected = index == selected, close_drawer = true, children = {label})
		entry.box.padding = core.inset(8)
		entries[index + 4] = app.sized(entry, core.grow(), core.fixed(54))
	}
	list := app.column(ctx, entries[:], gap = 10, padding = {12, 19, 12, 16}, align = .Stretch)
	return app.surface(app.scroll_view(ctx, list, key = 1), colors.sidebar)
}

manuscript :: proc(ctx: ^Context, chapter: ^reading.Chapter, key: core.ID) -> Widget {
	colors := ctx.theme.colors
	body := make([]Widget, 3 + len(chapter.paragraphs), ctx.allocator)
	body[0] = app.text(ctx, chapter.heading, size = 15, color = colors.focus)
	body[1] = app.text(ctx, chapter.title, size = 42, wrap = true, face = .Secondary)
	body[2] = {kind = .Separator, box = {height = core.fixed(1)}}
	for paragraph, i in chapter.paragraphs {
		body[i + 3] = app.text(ctx, paragraph, size = 20, wrap = true, face = .Secondary)
	}
	paper := app.surface(app.column(ctx, body, gap = 16, padding = core.inset(36), align = .Stretch), colors.elevated)
	paper = app.sized(paper, core.grow(maximum = 690), core.fit(minimum = 607))
	page := app.column(ctx, {app.text(ctx, "Manuscript", color = colors.focus), paper},
		gap = 17, padding = core.inset(22), align = .Center)
	return app.scroll_view(ctx, page, key)
}

inspector :: proc(ctx: ^Context, chapter: ^reading.Chapter, snapshot: Snapshot) -> Widget {
	colors := ctx.theme.colors
	items := make([dynamic]Widget, 0, 12, ctx.allocator)
	append(&items, Widget{kind = .Badge, label = chapter.stage, font_size = 13})
	if snapshot.tab == .Notebook {
		append(&items, app.text(ctx, "Revision note", size = 27, face = .Secondary, wrap = true),
			app.text(ctx, chapter.question, wrap = true))
	} else {
		append(&items, app.text(ctx, chapter.scene, size = 27, face = .Secondary, wrap = true),
			app.text(ctx, chapter.location, size = 13, color = colors.muted, wrap = true),
			Widget{kind = .Separator, box = {width = core.grow(), height = core.fixed(1)}},
			app.text(ctx, "Scene notes", color = colors.focus),
			app.text(ctx, chapter.note, wrap = true),
			app.text(ctx, "Characters", color = colors.focus))
		for name in chapter.characters { append(&items, app.text(ctx, name, wrap = true)) }
	}
	tabbar := app.row(ctx, {
		app.expanded(app.tab(ctx, "Scene", reading.Select_Tab(.Scene), group = 1, selected = snapshot.tab == .Scene)),
		app.expanded(app.tab(ctx, "Notebook", reading.Select_Tab(.Notebook), group = 1, selected = snapshot.tab == .Notebook)),
	}, gap = 1)
	details := app.column(ctx, items[:], gap = 12, padding = core.inset(18))
	tabs := app.sized(tabbar, core.grow(), core.fixed(46))
	return app.surface(app.column(ctx, {
		tabs, app.scroll_view(ctx, details, key = core.ID(snapshot.tab_revision + 1)),
	}, align = .Stretch), colors.surface)
}
