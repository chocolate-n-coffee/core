package main

import "core:fmt"
import "core:unicode/utf8"
import app "cnc:cnc_app"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Catalog_Page :: enum { Forms, Navigation, Data }
Catalog_Appearance :: enum { System, Light, Dark, Indigo }
Digest :: enum { Daily, Weekly }
Release_Filter :: enum { All, In_Progress, Complete }
Catalog_Action :: enum { Toggle_Updates, Toggle_Alerts, Save, Reset_Form, Open_Dialog, Close_Dialog, Toggle_Details }
Name_Changed :: distinct string
Volume_Changed :: distinct f32
Catalog_Message :: union {
	Catalog_Page, Catalog_Appearance, Digest, Release_Filter, Catalog_Action, Name_Changed, Volume_Changed,
}
Catalog_Command_Kind :: enum { None }
Catalog_Context :: app.Build_Context(Catalog_Message)
Catalog_Widget :: app.Widget(Catalog_Message)

Catalog_Form :: struct {
	name: [96]byte,
	name_length: int,
	digest: Digest,
	volume: f32,
	updates, alerts, saved: bool,
}

Catalog_Snapshot :: struct {
	page: Catalog_Page,
	appearance: Catalog_Appearance,
	filter: Release_Filter,
	form: Catalog_Form,
	dialog, details: bool,
}

CATALOG_INITIAL_FORM :: Catalog_Form{digest = .Weekly, volume = 0.45, alerts = true}
CATALOG_PAGES := [Catalog_Page]string{.Forms = "Forms", .Navigation = "Navigation & overlay", .Data = "Data"}

run_catalog :: proc() -> bool {
	return app.run(app.Application(Catalog_Snapshot, Catalog_Message, Catalog_Command_Kind){
		title = "CNC Storybook · Widget Catalog", width = 1080, height = 720, minimum = {590, 420},
		initial = {form = CATALOG_INITIAL_FORM}, update = update_catalog, view = catalog_view,
		preset = .Full_Bars,
	})
}

update_catalog :: proc(before: Catalog_Snapshot, message: Catalog_Message) -> (Catalog_Snapshot, Maybe(Catalog_Command_Kind)) {
	after := before
	switch value in message {
	case Catalog_Page:
		after.page = value
		after.dialog = false
	case Catalog_Appearance: after.appearance = value
	case Release_Filter: after.filter = value
	case Digest:
		after.form.digest = value
		after.form.saved = false
	case Volume_Changed:
		after.form.volume = clamp(f32(value), 0, 1)
		after.form.saved = false
	case Name_Changed:
		name := string(value)
		length := min(len(name), len(after.form.name))
		for length < len(name) && !utf8.rune_start(name[length]) { length -= 1 }
		// Text input is borrowed during dispatch. Store a UTF-8 prefix in the snapshot.
		after.form.name_length = copy(after.form.name[:], name[:length])
		after.form.saved = false
	case Catalog_Action:
		switch value {
		case .Toggle_Updates:
			after.form.updates = !before.form.updates
			after.form.saved = false
		case .Toggle_Alerts:
			after.form.alerts = !before.form.alerts
			after.form.saved = false
		case .Save: after.form.saved = after.form.name_length > 0
		case .Reset_Form: after.form = CATALOG_INITIAL_FORM
		case .Open_Dialog: after.dialog = true
		case .Close_Dialog: after.dialog = false
		case .Toggle_Details: after.details = !before.details
		}
	}
	return after, nil
}

catalog_view :: proc(snapshot: Catalog_Snapshot, ctx: ^Catalog_Context) -> Catalog_Widget {
	appearances := [Catalog_Appearance]string{.System = "System", .Light = "Light", .Dark = "Dark", .Indigo = "Indigo"}
	pickers: [len(appearances)]Catalog_Widget
	for label, appearance in appearances {
		pickers[int(appearance)] = app.button(ctx, label, appearance, key = 10 + core.ID(appearance),
			variant = .Ghost, selected = appearance == snapshot.appearance)
	}
	title := app.sized(app.text(ctx, "Widget catalog", size = 20), core.grow())
	toolbar := app.row(ctx, {title, app.text(ctx, "Preview theme", color = ctx.theme.colors.muted),
		app.row(ctx, pickers[:], gap = 3)}, gap = 12)

	pages: [len(CATALOG_PAGES)]Catalog_Widget
	for label, page in CATALOG_PAGES {
		pages[int(page)] = app.button(ctx, label, page, key = 20 + core.ID(page),
			variant = .Ghost, selected = page == snapshot.page, close_drawer = true)
	}
	navigation := app.surface(app.column(ctx, pages[:], gap = 6, padding = core.inset(12), align = .Stretch),
		ctx.theme.colors.sidebar)

	tokens := preview_theme(snapshot.appearance, ctx.theme)
	preview := Catalog_Context{allocator = ctx.allocator, viewport = ctx.viewport, theme = tokens}
	body: Catalog_Widget
	switch snapshot.page {
	case .Forms: body = catalog_form(&preview, snapshot.form)
	case .Navigation: body = catalog_navigation(&preview, snapshot.dialog, snapshot.details)
	case .Data: body = catalog_data(&preview, snapshot.filter)
	}
	return app.scaffold(ctx, app.theme_scope(body, tokens), top = toolbar, navigation = navigation, presets = false)
}

preview_theme :: proc(appearance: Catalog_Appearance, system: theme.Theme) -> theme.Theme {
	switch appearance {
	case .System: return system
	case .Light: return theme.LIGHT
	case .Dark: return theme.DARK
	case .Indigo:
		tokens := theme.DARK
		tokens.colors.canvas = {22, 25, 47, 255}
		tokens.colors.surface = {36, 42, 73, 255}
		tokens.colors.elevated = {42, 47, 82, 255}
		tokens.colors.border = {93, 100, 147, 255}
		tokens.colors.hover = {53, 61, 106, 255}
		tokens.colors.pressed = {65, 75, 125, 255}
		tokens.colors.accent = {174, 184, 255, 255}
		tokens.colors.on_accent = {27, 34, 77, 255}
		tokens.colors.focus = {211, 218, 255, 255}
		return tokens
	}
	return system
}

catalog_body :: proc(ctx: ^Catalog_Context, title: string, card: Catalog_Widget, key: core.ID) -> Catalog_Widget {
	content := app.column(ctx, {app.text(ctx, title, size = ctx.theme.text.title), card}, gap = ctx.theme.space.lg,
		align = .Stretch)
	page := app.column(ctx, {app.sized(content, core.grow(maximum = 680))},
		padding = core.inset(ctx.theme.space.xl), align = .Center)
	return app.surface(app.scroll_view(ctx, page, key), ctx.theme.colors.canvas)
}

catalog_card :: proc(ctx: ^Catalog_Context, children: []Catalog_Widget) -> Catalog_Widget {
	card := app.card(ctx, children)
	card.box.gap = ctx.theme.space.md
	card.box.padding = core.inset(ctx.theme.space.lg)
	card.box.align = .Stretch
	return card
}

catalog_form :: proc(ctx: ^Catalog_Context, input: Catalog_Form) -> Catalog_Widget {
	form := input
	name := string(form.name[:form.name_length])
	label_buffer: [32]byte
	volume := fmt.bprintf(label_buffer[:], "Alert volume  %.0f%%", form.volume * 100)
	digest := app.radio_group(ctx, {
		{label = "Daily", message = Digest.Daily, key = 1, selected = form.digest == .Daily},
		{label = "Weekly", message = Digest.Weekly, key = 2, selected = form.digest == .Weekly},
	}, group = 1)
	digest.box.flow = .Row
	digest.box.gap = ctx.theme.space.sm
	saved := app.badge(ctx, "Saved")
	saved.foreground = ctx.theme.colors.success
	actions := app.row(ctx, {
		app.button(ctx, "Save preferences", Catalog_Action.Save, key = 7, variant = .Primary,
			disabled = form.name_length == 0),
		app.button(ctx, "Reset", Catalog_Action.Reset_Form, key = 8, variant = .Outline),
		saved if form.saved else Catalog_Widget{},
	}, gap = ctx.theme.space.sm)
	card := catalog_card(ctx, {
		app.text(ctx, "Display name"),
		app.text_field(ctx, name, proc(value: string) -> Catalog_Message {
			return Name_Changed(value)
		}, placeholder = "Enter your name", key = 3),
		app.separator(ctx),
		app.checkbox(ctx, "Send product updates", form.updates, Catalog_Action.Toggle_Updates, key = 4),
		app.switch_control(ctx, "Desktop alerts", form.alerts, Catalog_Action.Toggle_Alerts, key = 5),
		app.text(ctx, "Digest frequency"),
		digest,
		app.text(ctx, volume),
		app.slider(ctx, form.volume, proc(value: f32) -> Catalog_Message {
			return Volume_Changed(value)
		}, key = 6, disabled = !form.alerts),
		actions,
	})
	return catalog_body(ctx, "Notification preferences", card, 31)
}

catalog_navigation :: proc(ctx: ^Catalog_Context, dialog, details: bool) -> Catalog_Widget {
	panel := catalog_card(ctx, {
		app.text(ctx, "Release notes", size = ctx.theme.text.heading),
		app.text(ctx, "Documentation and theme review are complete. Keyboard review and installer packaging are in progress.", wrap = true),
		app.row(ctx, {app.button(ctx, "Close dialog", Catalog_Action.Close_Dialog, key = 1, variant = .Primary)}),
	})
	trigger := app.tooltip(ctx, app.button(ctx, "Open dialog", Catalog_Action.Open_Dialog, key = 1, variant = .Primary),
		"Escape closes the dialog and returns focus")
	note := app.text(ctx, "A narrow layout moves navigation into the Nav drawer.", wrap = true)
	card := catalog_card(ctx, {
		app.accordion(ctx, {{label = "Responsive navigation", key = 1, open = details,
			toggle = Catalog_Action.Toggle_Details, body = note}}),
		app.row(ctx, {app.dialog(ctx, trigger, panel, dialog, Catalog_Action.Close_Dialog)}),
	})
	return catalog_body(ctx, "Navigation & overlay", card, 32)
}

Release_Item :: struct { title: string, progress: f32 }
RELEASE_ITEMS := [4]Release_Item{
	{"Documentation", 1}, {"Keyboard review", 0.75}, {"Installer packaging", 0.4}, {"Theme review", 1},
}

catalog_data :: proc(ctx: ^Catalog_Context, filter: Release_Filter) -> Catalog_Widget {
	labels := [Release_Filter]string{.All = "All", .In_Progress = "In progress", .Complete = "Complete"}
	tabs: [len(labels)]app.Choice(Catalog_Message)
	for label, item in labels {
		tabs[int(item)] = {label = label, message = item, key = 1 + core.ID(item), selected = item == filter}
	}
	rows: [3 + len(RELEASE_ITEMS)]Catalog_Widget
	data: [len(RELEASE_ITEMS)]app.Table_Row
	rows[0] = app.tabs(ctx, tabs[:], group = 1)
	rows[1] = app.separator(ctx)
	count := 2
	for item, index in RELEASE_ITEMS {
		complete := item.progress >= 1
		if (filter == .Complete && !complete) || (filter == .In_Progress && complete) { continue }
		buffer: [12]byte
		status := "Complete" if complete else "In progress"
		percentage := fmt.bprintf(buffer[:], "%.0f%%", 100 * item.progress)
		cells := make([]string, 2, ctx.allocator)
		cells[0], cells[1] = item.title, status
		data[count - 2] = {cells, 10 + core.ID(index)}
		label := app.sized(app.text(ctx, item.title), core.grow())
		badge := app.badge(ctx, status)
		badge.foreground = ctx.theme.colors.success if complete else ctx.theme.colors.muted
		progress := app.progress(ctx, item.progress)
		rows[count] = app.column(ctx, {
			app.row(ctx, {label, badge}, gap = ctx.theme.space.sm),
			app.row(ctx, {progress, app.sized(app.text(ctx, percentage, color = ctx.theme.colors.muted), core.fixed(44))},
				gap = ctx.theme.space.sm),
		}, gap = ctx.theme.space.xs, align = .Stretch)
		rows[count].key = 10 + core.ID(index)
		count += 1
	}
	rows[count] = app.table(ctx, {{title = "Task", weight = 2}, {title = "Status", weight = 1}}, data[:count - 2])
	count += 1
	return catalog_body(ctx, "Release progress", catalog_card(ctx, rows[:count]), 33)
}
