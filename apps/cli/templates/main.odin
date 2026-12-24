package main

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
		initial = {page = .Overview},
		reload_valid = proc(s: model.Snapshot) -> bool { return s.page==.Overview || s.page==.Notes },
		update = model.transition,
		view = workspace,
	})
	if !ok { panic("Could not start CNC") }
}

workspace :: proc(snapshot: model.Snapshot, ctx: ^Context) -> Widget {
	theme := ctx.theme
	overview := snapshot.page == .Overview
	title := "Overview" if overview else "Notes"
	message := "Edit the app to add your first view." if overview else
		"This view changes when the actor receives a navigation event."

	body := app.column(ctx, {
		app.text(ctx, title, size = theme.text.title),
		app.text(ctx, message, wrap = true, color = theme.colors.muted),
	}, gap = theme.space.md, padding = core.inset(theme.space.lg), align = .Stretch)

	nav := app.column(ctx, {
		app.button(ctx, "Overview", model.Navigate(.Overview), selected = overview, close_drawer = true),
		app.button(ctx, "Notes", model.Navigate(.Notes), selected = !overview, close_drawer = true),
	}, gap = theme.space.xs, padding = core.inset(theme.space.md), align = .Stretch)

	status := app.padding(ctx, theme.space.xs,
		app.text(ctx, "CNC starter", size = theme.text.caption, color = theme.colors.muted))
	return app.scaffold(ctx, body,
		top = app.text(ctx, PROJECT_TITLE),
		navigation = app.surface(nav, theme.colors.sidebar),
		status = app.surface(status, theme.colors.surface))
}
