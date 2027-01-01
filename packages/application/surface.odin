package application

import core "cnc:cnc_core"
import state "cnc:cnc_state"
import theme "cnc:cnc_theme"

Surface_Hint :: enum { Inherit, Native, Canvas }

on_surface :: proc(widget: Widget($M), hint: Surface_Hint) -> Widget(M) {
	result := widget
	result.surface_hint = hint
	return result
}

// Presenters borrow the frame. Copy labels before returning to the host loop.
Surface_Node :: struct($M: typeid) {
	id, parent: core.ID,
	item: Widget(M),
	bounds, clip: core.Rect,
	enabled, modal, shade, blocked, popup: bool,
	look: theme.Appearance,
	divider_thickness: f32,
}

present_nodes :: proc(session: ^Session($M), present: proc(Surface_Node(M)) -> bool) {
	frame := &session.frame
	input := session.navigation.scene.interaction
	for node, index in frame.nodes {
		parent := node.parent.id if node.parent != nil else core.ID(0)
		blocked := frame.modal && index < frame.modal_layer
		enabled := node.interactive && !node.widget.disabled && !blocked
		item := node.widget
		item.font_size = font_size(node)
		t := node.colors
		divider_thickness: f32
		look := theme.Appearance{ink = t.colors.ink}
		#partial switch item.kind {
		case .Button, .Menu_Item, .Tab:
			look = theme.appearance(t, item.variant, {input.hovered == node.id,
				input.pressed == node.id, input.focused == node.id, item.selected, !enabled, input.focused == node.id && input.focus_visible})
		case .Card: look.fill, look.radius = t.colors.elevated, t.radius.lg
		case .Badge: look.fill, look.radius = t.colors.hover, t.radius.pill
		case .Separator: look.fill = t.colors.border
		case .Divider:
			look.fill,look.ink,divider_thickness = divider_appearance(node,input)
		case .Text_Field: look.fill, look.border, look.radius = t.colors.surface, t.colors.border, t.radius.md
		}
		look.fill = item.background.? or_else look.fill
		if style,ok:=item.panel.?; ok {
			look.fill,look.border,look.radius=style.fill,style.border,style.radius
		}
		look.ink = item.foreground.? or_else look.ink
		if present({node.id, parent, item, node.layout.bounds, node.layout.clip, enabled,
			node == frame.modal_node, frame.modal_shade, blocked, frame.popup_dismiss != nil, look, divider_thickness}) {
			if ancestor:=rounded_ancestor(node); ancestor!=nil {
				paint_clipped(node,input,node.layout.clip,ancestor)
				continue
			}
			frame.canvas->set_clip(node.layout.clip)
			paint_node(node, input)
			if node.layout.scroll_limit > 0 { paint_scrollbar(node) }
			frame.canvas->clear_clip()
		}
	}
}

@(private)
active_control :: proc(session: ^Session($M), id: core.ID) -> ^View_Node(M) {
	for c in session.frame.controls {
		if c.id == id && !c.disabled { return session.frame.by_id[id] }
	}
	return nil
}

replace_text :: proc(session: ^Session($M), id: core.ID, value: string) -> bool {
	node := active_control(session,id)
	if node == nil || node.widget.on_text == nil { return false }
	text := value
	if limit := node.widget.digit_limit; limit > 0 { text = otp_digits(value,limit) }
	return state.send(session.ref, node.widget.on_text(text))
}

set_control_value :: proc(session: ^Session($M), id: core.ID, value: f32) -> bool {
	node := active_control(session,id)
	if node == nil || node.widget.on_value == nil || value != value { return false }
	return state.send(session.ref, node.widget.on_value(resize_value(node,value)))
}
