package application

import "core:strings"
import core "cnc:cnc_core"

Placement :: enum { Below, Center, Bottom_End, Left, Right, Bottom, Hover }

@(private)
Portal :: struct($M: typeid) { anchor: ^View_Node(M), content: Widget(M) }

// The supplied state controls whether the overlay is open. Modal overlays
// isolate pointer and keyboard interaction and restore focus after dismissal.
overlay :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M), placement: Placement,
	open: bool, modal := false, on_dismiss: Maybe(M) = nil) -> Widget(M) {
	node := Widget(M){kind = .Overlay, box = trigger.box, placement = placement,
		children = children_in(ctx, {trigger, content}), modal = modal, on_dismiss = on_dismiss}
	if !open { node.children = node.children[:1] }
	node.box.padding = {}
	node.box.scroll = false
	node.box.clip = false
	node.box.align = .Stretch
	node.box.flow = .Stack
	return node
}

dialog :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M), open: bool, on_dismiss: M) -> Widget(M) {
	return overlay(ctx, trigger, content, .Center, open, true, on_dismiss)
}

alert_dialog :: proc(ctx: ^Build_Context($M), trigger: Widget(M), open: bool, title, description: string,
	cancel, confirm: M, confirm_label := "Confirm") -> Widget(M) {
	content := card(ctx, {
		text(ctx, title, ctx.theme.text.heading, wrap = true),
		text(ctx, description, wrap = true),
		row(ctx, {button(ctx, "Cancel", cancel), button(ctx, confirm_label, confirm, variant = .Danger)}, gap = ctx.theme.space.sm),
	})
	content.box.align = .Stretch
	return dialog(ctx, trigger, content, open, cancel)
}

popover :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M), open: bool, on_dismiss: M) -> Widget(M) {
	return overlay(ctx, trigger, content, .Below, open, true, on_dismiss)
}

menu :: proc(ctx: ^Build_Context($M), choices: []Choice(M)) -> Widget(M) {
	items := make([]Widget(M), len(choices), ctx.allocator)
	for item, i in choices {
		items[i] = button(ctx, item.label, item.message, item.key, .Ghost, item.selected, item.disabled)
		items[i].kind = .Menu_Item
		items[i].icons = item.icons
	}
	panel := card(ctx, items)
	panel.box.align = .Stretch
	panel.box.padding = core.inset(ctx.theme.space.xs)
	panel.box.scroll = true
	return panel
}

dropdown_menu :: proc(ctx: ^Build_Context($M), trigger: Widget(M), choices: []Choice(M), open: bool,
	on_dismiss: M) -> Widget(M) {
	return popover(ctx, trigger, menu(ctx, choices), open, on_dismiss)
}

select_control :: proc(ctx: ^Build_Context($M), label: string, choices: []Choice(M), open: bool,
	on_open, on_dismiss: M, key: core.ID = 0) -> Widget(M) {
	return dropdown_menu(ctx, button(ctx, label, on_open, key), choices, open, on_dismiss)
}

combobox :: proc(ctx: ^Build_Context($M), field: Widget(M), filtered: []Choice(M), open: bool,
	on_dismiss: M) -> Widget(M) {
	return overlay(ctx, field, menu(ctx, filtered), .Below, open, false, on_dismiss)
}

command_palette :: proc(ctx: ^Build_Context($M), trigger, search: Widget(M), matches: []Choice(M),
	open: bool, on_dismiss: M, selection:^Selection=nil) -> Widget(M) {
	if selection!=nil && open {
		return dialog(ctx,trigger,card(ctx,{suggestions(ctx,search,matches,selection,on_dismiss)}),true,on_dismiss)
	}
	content := card(ctx, {search, menu(ctx, matches)})
	content.box.align = .Stretch
	return dialog(ctx, trigger, content, open, on_dismiss)
}

context_menu :: proc(ctx: ^Build_Context($M), trigger: Widget(M), choices: []Choice(M), open: bool,
	on_open, on_dismiss: M) -> Widget(M) {
	anchor := trigger
	anchor.on_context = on_open
	return dropdown_menu(ctx, anchor, choices, open, on_dismiss)
}

toast :: proc(ctx: ^Build_Context($M), anchor: Widget(M), message: string, visible: bool, on_dismiss: M) -> Widget(M) {
	content := card(ctx, {text(ctx, message, wrap = true), button(ctx, "Dismiss", on_dismiss, variant = .Ghost)})
	content.box.align = .Stretch
	return overlay(ctx, anchor, content, .Bottom_End, visible)
}

tooltip :: proc(ctx: ^Build_Context($M), child: Widget(M), help: string) -> Widget(M) {
	node := child
	node.hint = strings.clone(help, ctx.allocator)
	return node
}

@(private)
place_portals :: proc(frame: ^Frame($M), interaction: core.Interaction) {
	viewport := frame.root_bounds
	for current := 0; current < len(frame.portals); current += 1 {
		portal := frame.portals[current]
		anchor := portal.anchor
		w := anchor.widget
		r := anchor.layout.bounds
		if w.placement == .Hover {
			trigger := cast(^View_Node(M))anchor.layout.children[0].user
			if trigger.id != interaction.hovered && trigger.id != interaction.focused { continue }
		}
		if (w.placement == .Below || w.placement == .Hover) && (anchor.layout.clip.w <= 0 || anchor.layout.clip.h <= 0) { continue }
		if frame.modal && !w.modal {
			inside := false
			for ancestor := anchor; ancestor != nil; ancestor = ancestor.parent {
				if ancestor == frame.modal_node { inside = true; break }
			}
			if !inside { continue }
		}
		if w.modal {
			clear(&frame.controls)
			frame.modal = true
			frame.modal_depth += 1
			frame.modal_dismiss = w.on_dismiss
			frame.modal_layer = len(frame.nodes)
			frame.modal_shade = w.placement != .Below
		}
		first := len(frame.nodes)
		panel := build_node(frame, portal.content, anchor.colors, anchor.zone, anchor.id, 1, true)
		panel.parent = anchor
		panel.portal_root = true
		panel.layout.box.clip = true
		metrics := anchor.colors.components
		wide := max(1,metrics.sheet)
		if w.placement == .Center { wide = metrics.dialog }
		if w.placement == .Below || w.placement == .Hover {
			wide = max(metrics.popup,r.w,panel.layout.box.width.minimum)
		}
		width := min(max(0, viewport.w - 16), wide)
		limit := max(0, viewport.h - 16)
		if w.placement == .Bottom { width = viewport.w }
		core.measure_layout(&panel.layout, width)
		height := min(limit, panel.layout.preferred.h)
		x := viewport.x + (viewport.w - width) / 2
		y := viewport.y + (viewport.h - height) / 2
		#partial switch w.placement {
		case .Left, .Right:
			height, y = viewport.h, viewport.y
			x = viewport.x if w.placement == .Left else viewport.x + viewport.w - width
		case .Bottom:
			x, y = viewport.x, viewport.y + viewport.h - height
		case .Below, .Hover:
			x = clamp(r.x, viewport.x + 8, viewport.x + viewport.w - width - 8)
			y = r.y + r.h + 4
			if y + height > viewport.y + viewport.h - 8 { y = max(viewport.y + 8, r.y - height - 4) }
		case .Bottom_End:
			x, y = viewport.x + viewport.w - width - 8, viewport.y + viewport.h - height - 8
		}
		bounds := core.Rect{x, y, width, height}
		if w.modal { frame.modal_bounds, frame.modal_node = bounds, panel }
		else if _, dismissable := w.on_dismiss.?; dismissable {
			frame.popup_dismiss = w.on_dismiss
			frame.popup_bounds, frame.popup_anchor = bounds, anchor.layout.clip
			frame.popup_first_control = len(frame.controls)
		}
		core.place_measured(&panel.layout, bounds, viewport)
		register_region(frame, first)
	}
}

@(private)
paint_tooltip :: proc(frame: ^Frame($M), node: ^View_Node(M)) {
	r, viewport := node.layout.clip, frame.root_bounds
	text := node.widget.hint
	colors := node.colors.colors
	size := node.colors.text.caption
	width := min(viewport.w, frame.canvas->text_width(text, size) + 12)
	height := frame.canvas->line_height(size) + 8
	x := clamp(r.x, viewport.x, viewport.x + viewport.w - width)
	y := r.y + r.h + 4
	if y + height > viewport.y + viewport.h { y = max(viewport.y, r.y - height - 4) }
	fill(frame.canvas, {x, y, width, height}, colors.elevated)
	frame.canvas->stroke_rect({x, y, width, height}, 1, colors.border)
	frame.canvas->text(text, x + 6, y + 4, size, colors.ink, width - 12)
}
