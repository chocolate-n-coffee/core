package application

import "core:mem"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
View_Node :: struct($M: typeid) {
	layout: core.Layout_Node,
	widget: Widget(M),
	colors: ^theme.Theme,
	canvas: ^Canvas,
	id: core.ID,
	zone: core.Zone,
	interactive, portal_root: bool,
	edit: ^Field_State,
	parent: ^View_Node(M),
	subtree_end: int,
	cache: ^Node_Cache,
}

@(private)
Frame :: struct($M: typeid) {
	allocator: mem.Allocator,
	canvas: ^Canvas,
	nodes: [dynamic]^View_Node(M),
	controls: [dynamic]core.Control,
	by_id: map[core.ID]^View_Node(M),
	scroll: ^map[core.ID]Scroll_State,
	edits: ^map[core.ID]^Field_State,
	clock: Clock,
	sequence: u64,
	rows: ^Retained_Scene(M),
	layout_reused, paint_reused: int,
	modal_depth: int,
	refresh: bool,
	scaffold, has_sidebar: bool,
	sidebar: ^Sidebar_Runtime,
	shell: core.Scaffold_Layout,
	root_bounds: core.Rect,
	overlay_start: int,
	portals: [dynamic]Portal(M),
	modal_layer: int,
	modal: bool,
	modal_dismiss: Maybe(M),
	modal_bounds: core.Rect,
	modal_shade: bool,
	modal_node: ^View_Node(M),
	popup_dismiss: Maybe(M),
	popup_bounds, popup_anchor: core.Rect,
	popup_first_control: int,
}

@(private)
build_frame :: proc(frame: ^Frame($M), ctx: ^Build_Context(M), widget: Widget(M), scene: core.Scene_State) {
	frame.root_bounds = ctx.viewport
	frame.overlay_start = -1
	frame.modal_layer = -1
	frame.portals = make([dynamic]Portal(M), 0, 4, frame.allocator)
	defer place_portals(frame,scene.interaction)
	tokens := new(theme.Theme, frame.allocator)
	tokens^ = widget.theme_override.? or_else ctx.theme
	if tokens.components == {} { tokens.components = theme.DEFAULT_COMPONENTS }
	if widget.kind != .Scaffold {
		add_region(frame, widget, tokens, ctx.viewport, .Content, 1)
		return
	}
	frame.scaffold = true
	slots: core.Slots
	for slot in core.Slot {
		if widget.children[int(slot) + 1].kind != .Empty { slots += {slot} }
	}
	if widget.selected || .Navigation in slots || .Inspector in slots { slots += {.Top} }
	metrics := tokens.metrics.scaffold
	navigation := widget.children[2]
	if navigation.sidebar != nil && frame.sidebar != nil {
		frame.has_sidebar = true
		local := ctx^
		local.theme = tokens^
		navigation = sidebar_panel(&local,navigation,frame.sidebar,metrics.content_min)
		metrics.nav_width = frame.sidebar.width
		if metrics.nav_width <= 0 { slots -= {.Navigation} }
	}
	frame.shell = core.arrange_scaffold(ctx.viewport, {slots, scene.preset, scene.drawer, metrics})
	shell := frame.shell
	add_region(frame, widget.children[0], tokens, shell.views[.Content], .Content, 1,
		input = shell.drawer == .None)
	for panel in ([2]core.Drawer{.Navigation, .Inspector}) {
		if shell.drawer == panel { continue }
		content := navigation if panel == .Navigation else widget.children[3]
		view := core.drawer_view(panel)
		add_region(frame, content, tokens, shell.views[view], core.view_zone(view), core.ID(3) if view == .Navigation else core.ID(4),
			input = shell.drawer == .None && !(panel == .Navigation && frame.has_sidebar && frame.sidebar.state.hidden))
	}
	if shell.drawer != .None {
		frame.overlay_start = len(frame.nodes)
		content := navigation if shell.drawer == .Navigation else widget.children[3]
		view := core.drawer_view(shell.drawer)
		add_region(frame, content, tokens, shell.views[view], core.view_zone(view), core.ID(3) if view == .Navigation else core.ID(4))
	}
	status := widget.children[4]
	add_region(frame, status, tokens, shell.status, .Chrome, 5, input = shell.drawer == .None)
	bar := widget.children[1]
	if .Top in slots {
		chrome := make([dynamic]Widget(M), 0, 6, frame.allocator)
		if frame.has_sidebar {
			s := frame.sidebar
			if s.geometry.drawer {
				open := shell.drawer == .Navigation
				append(&chrome,sidebar_chrome(M,"Hide sidebar" if open else "Show sidebar","☰",core.NAV_TRIGGER))
			} else {
				append(&chrome,sidebar_chrome(M,"Show sidebar" if s.state.hidden else "Hide sidebar","☰",SIDE_TOGGLE))
				if !s.state.hidden && s.geometry.collapsible {
					compact := s.geometry.collapsed
					append(&chrome,sidebar_chrome(M,"Expand sidebar" if compact else "Collapse sidebar","»" if compact else "«",SIDE_COLLAPSE))
				}
			}
		}
		if bar.kind != .Empty { append(&chrome, expanded(bar)) }
		if widget.selected {
			for preset in core.Preset {
				labels := [core.Preset]string{.Full_Bars = "Full bars", .Sidebar_To_Top = "Sidebar top", .Full_Sidebar = "Full sidebar"}
				append(&chrome, chrome_button(M, labels[preset], core.PRESET_FIRST + core.ID(preset), scene.preset == preset))
			}
		}
		if !frame.has_sidebar && .Navigation in shell.available { append(&chrome, chrome_button(M, "Nav", core.NAV_TRIGGER, shell.drawer == .Navigation)) }
		if .Inspector in shell.available { append(&chrome, chrome_button(M, "Details", core.INSPECTOR_TRIGGER, shell.drawer == .Inspector)) }
		top := row(ctx, chrome[:], tokens.space.xs)
		top.box.padding = core.inset(tokens.space.sm)
		top.background = tokens.colors.surface
		add_region(frame, top, tokens, shell.top, .Chrome, 6)
	}
}

@(private)
chrome_button :: proc($M: typeid, label: string, id: core.ID, selected: bool) -> Widget(M) {
	return {kind = .Button, label = label, key = id, selected = selected, variant = .Ghost}
}

@(private)
add_region :: proc(frame: ^Frame($M), widget: Widget(M), tokens: ^theme.Theme, bounds: core.Rect,
	zone: core.Zone, scope: core.ID, input := true) {
	if widget.kind == .Empty || bounds.w <= 0 || bounds.h <= 0 { return }
	first := len(frame.nodes)
	node := build_node(frame, widget, tokens, zone, scope, 0, input)
	node.layout.box.clip = true
	core.layout(&node.layout, bounds)
	register_region(frame, first)
}

@(private)
node_id :: proc(scope, key: core.ID, index: int, kind: Kind) -> core.ID {
	if key >= core.PRESET_FIRST { return key }
	part := u64(key) if key != 0 else u64(index + 1)
	// Mix the parent path with the kind and either the explicit key or slot.
	hash := (u64(scope) ~ (part * 0x9e3779b97f4a7c15) ~ (u64(kind) + 1)) * 0xbf58476d1ce4e5b9
	if key != 0 { hash ~= 0x94d049bb133111eb }
	return core.ID((hash & 0x7fff_ffff_ffff_ffff) | 1)
}

@(private)
build_node :: proc(frame: ^Frame($M), widget: Widget(M), inherited: ^theme.Theme, zone: core.Zone,
	scope: core.ID, index: int, input: bool, cache: ^Node_Cache = nil, valid := false) -> ^View_Node(M) {
	node := new(View_Node(M), frame.allocator)
	node.widget, node.canvas, node.zone = widget, frame.canvas, zone
	if !input { node.widget.disabled = true }
	node.id = node_id(scope, widget.key, index, widget.kind)
	node.colors, node.interactive = inherited, input
	if override, custom := widget.theme_override.?; custom {
		node.colors = new(theme.Theme, frame.allocator)
		node.colors^ = override
	}
	if role, ok := widget.text_role.?; ok {
		style := node.colors.styles[role]
		if style.size > 0 { node.widget.font_size = style.size }
		node.widget.line_height = style.line_height
		node.widget.face = style.face
		if style.weight >= 600 {
			node.widget.face = .Mono_Bold if style.face == .Mono else .Bold
		}
	}
	if widget.kind==.Card && widget.panel==nil && widget.background==nil {
		node.widget.panel=node.colors.panel
	}
	node.layout.box = widget.box
	if style,ok:=node.widget.panel.?; ok && style.clip { node.layout.box.clip=true }
	node.layout.user = node
	if widget.split != nil { node.layout.arrange_width = size_split(M) }
	if widget.box.scroll {
		if frame.has_sidebar && zone == .Navigation { frame.sidebar.scroll = node.id }
		entry := frame.scroll^[node.id]
		node.layout.offset = f32(1e30) if widget.follow_end else entry.offset
		frame.scroll^[node.id] = {entry.offset, frame.sequence}
	}
	if widget.kind == .Text_Field { node.edit = field_for(frame.edits, node.id, widget.label, widget.multiline, frame.sequence) }
	#partial switch widget.kind {
	case .Text, .Button, .Tab, .Badge, .Progress, .Checkbox, .Switch, .Radio, .Slider, .Text_Field, .Menu_Item:
		node.layout.measure = measure_node(M)
	}
	append(&frame.nodes, node)
	source := widget.children
	if widget.kind == .Overlay && len(source) == 2 {
		if input && !widget.disabled { append(&frame.portals, Portal(M){anchor = node, content = source[1]}) }
		source = source[:1]
	}
	cached: []Node_Cache
	restore := valid
	if cache != nil {
		node.cache = cache
		cached = cache.children
		if valid {
			node.layout.preferred = cache.preferred
			node.layout.bounds, node.layout.clip = cache.bounds, cache.clip
			node.layout.inherited_clip = cache.inherited_clip
			node.layout.scroll_limit = cache.scroll_limit
			node.layout.reuse_measure = true
			node.layout.reuse_place = cache.offset == node.layout.offset
		}
	} else if tree := widget.retention; tree != nil && tree.sequence != frame.sequence && len(tree.children) == len(source) {
		// The root may have been resized or styled by the caller. Only its
		// immutable children can skip layout. Never share a cache twice per draw.
		cached = tree.children
		restore = tree.sequence != 0 && tree.theme == node.colors^ && tree.scale == frame.canvas.scale
		tree.sequence, tree.theme, tree.scale = frame.sequence, node.colors^, frame.canvas.scale
	}
	children := make([]^core.Layout_Node, len(source), frame.allocator)
	for child, i in source {
		child_cache: ^Node_Cache
		if i < len(cached) { child_cache = &cached[i] }
		entry := build_node(frame, child, node.colors, zone, node.id, i, input && !widget.disabled, child_cache, restore)
		if !entry.layout.reuse_place { node.layout.reuse_place = false }
		entry.parent = node
		children[i] = &entry.layout
	}
	node.layout.children = children
	node.subtree_end = len(frame.nodes)
	return node
}

@(private)
register_region :: proc(frame: ^Frame($M), from: int) {
	for index := from; index < len(frame.nodes); index += 1 {
		node := frame.nodes[index]
		if node.widget.suggestions!=nil { register_suggestions(node) }
		if node.widget.scroll_handle!=nil { update_scroll(frame,index) }
		register_node(frame, node)
		if node.widget.kind == .Virtual_List { materialize_rows(frame, node) }
	}
}

@(private)
register_node :: proc(frame: ^Frame($M), node: ^View_Node(M)) {
	widget := node.widget
	if widget.box.scroll {
		node.layout.offset = clamp(node.layout.offset, 0, node.layout.scroll_limit)
		frame.scroll^[node.id] = {node.layout.offset, frame.sequence}
		frame.by_id[node.id] = node
	}
	if cache := node.cache; cache != nil {
		if node.layout.reuse_place { frame.layout_reused += 1 }
		cache.measured, cache.scale, cache.interactive = true, frame.canvas.scale, node.interactive
		cache.bounds, cache.clip = node.layout.bounds, node.layout.clip
		cache.preferred, cache.inherited_clip = node.layout.preferred, node.layout.inherited_clip
		cache.offset, cache.scroll_limit = node.layout.offset, node.layout.scroll_limit
	}
	if !node.interactive { return }
	_, has_action := widget.on_press.?
	_, has_menu := widget.on_context.?
	if !has_action && !has_menu && widget.on_value == nil && widget.on_text == nil && widget.key < core.PRESET_FIRST { return }
	role := core.Role.Button
	#partial switch widget.kind {
	case .Tab: role = .Tab
	case .Checkbox: role = .Checkbox
	case .Switch: role = .Switch
	case .Radio: role = .Radio
	case .Slider: role = .Slider
	case .Text_Field: role = .Text_Field
	case .Menu_Item: role = .Menu_Item
	case .Divider: role = .Divider
	}
	group := widget.tab_group
	if core.grouped(role) && node.parent != nil { group = node_id(node.parent.id, group, 0, widget.kind) }
	control := core.Control{id = node.id, role = role,
		group = group, zone = node.zone, bounds = node.layout.bounds, clip = node.layout.clip,
		label = widget.label, disabled = widget.disabled, selected = widget.selected}
	append(&frame.controls, control)
	frame.by_id[node.id] = node
}

@(private)
font_size :: proc(node: ^View_Node($M)) -> f32 {
	if node.widget.font_size > 0 { return node.widget.font_size }
	if node.widget.kind == .Tab { return node.colors.metrics.tab.font_size }
	if node.widget.kind == .Button { return node.colors.metrics.button.font_size }
	return node.colors.text.body
}

@(private)
measure_node :: proc($M: typeid) -> core.Measure_Box {
	return proc(user: rawptr, width: f32) -> core.Size {
		node := cast(^View_Node(M))user
		widget := &node.widget
		metrics := &node.colors.metrics
		#partial switch widget.kind {
		case .Progress: return {120, 8}
		case .Slider: return {120, 28}
		case .Button, .Menu_Item:
			if len(widget.children) > 0 { return {0, metrics.button.min_height} }
		}

		// Layout consumes only width in the intrinsic pass and height after sizing.
		size := font_size(node)
		label_w, line: f32
		if width < 0 {
			if widget.kind != .Text_Field || !widget.multiline {
				label_w = node.canvas->text_width(widget.label, size, widget.face)
				if has_icons(widget.icons) {
					label_w = icon_content_width(widget.icons, label_w)
				}
			}
		} else if widget.kind == .Text && widget.wrap {
			if widget.line_height > 0 { return {width, styled_lines(node, {w=width}, {}, false)} }
			return node.canvas->measure_wrapped(widget.label, size, width, widget.face)
		} else {
			line = max(widget.line_height, node.canvas->line_height(size, widget.face))
		}
		#partial switch widget.kind {
		case .Text: return {label_w, line}
		case .Button, .Menu_Item:
			target := metrics.button.min_height
			if has_icons(widget.icons) {
				side := widget.icons.size if widget.icons.size>0 else 16
				return {max(target,label_w+2*metrics.button.padding_x),max(target,side,line+2*metrics.button.padding_y)}
			}
			return {label_w + 2 * metrics.button.padding_x, max(target, line + 2 * metrics.button.padding_y)}
		case .Tab:
			return {label_w + 2 * metrics.tab.padding_x, max(metrics.tab.min_height, line + 2 * metrics.tab.padding_y)}
		case .Badge: return {label_w + 16, line + 6}
		case .Checkbox, .Switch, .Radio: return {label_w + 48, max(28, line + 8)}
		case .Text_Field:
			if width >= 0 && widget.multiline && widget.min_rows > 0 && node.edit != nil {
				rows := wrap_field(node, width)
				return {120, f32(clamp(rows, widget.min_rows, max(widget.min_rows, widget.max_rows))) * line + 12}
			}
			return {max(label_w + 16, 120), max(32, (3 if widget.multiline else 1) * line + 12)}
		}
		return {}
	}
}

@(private)
paint_frame :: proc(frame: ^Frame($M), viewport: core.Rect, tokens: theme.Theme, interaction: core.Interaction) {
	frame.canvas->clear_clip()
	fill(frame.canvas, viewport, tokens.colors.canvas)
	glass_end := -1
	for node, index in frame.nodes {
		if index == glass_end {
			frame.canvas->end_glass()
			glass_end = -1
		}
		if index == frame.overlay_start {
			frame.canvas->clear_clip()
			body := frame.shell.views[.Content]
			fill(frame.canvas, {viewport.x, body.y, viewport.w, body.h}, tokens.colors.shade)
		}
		if index == frame.modal_layer && frame.modal_shade {
			frame.canvas->clear_clip()
			fill(frame.canvas, viewport, tokens.colors.shade)
		}
		if node.layout.clip.w <= 0 || node.layout.clip.h <= 0 { continue }
		if ancestor:=rounded_ancestor(node); ancestor!=nil {
			paint_clipped(node,interaction,node.layout.clip,ancestor)
			continue
		}
		frame.canvas->set_clip(node.layout.clip)
		if radius, ok := node.widget.glass_radius.?; ok && glass_end < 0 {
			r := node.layout.bounds
			radius = min(radius, min(r.w, r.h)/2)
			color := node.widget.background.? or_else node.colors.colors.elevated
			if frame.canvas.begin_glass != nil && frame.canvas.end_glass != nil &&
			   frame.canvas->begin_glass(r, radius, color) {
				glass_end = node.subtree_end
			} else {
				frame.canvas->fill_rounded(r, radius, color)
			}
		}
		if cache := node.cache; cache != nil && frame.canvas.begin_paint != nil && frame.canvas.end_paint != nil &&
		   node.widget.paint == nil && node.widget.kind != .Text_Field && node.colors.painter == nil {
			state := [3]bool{interaction.hovered == node.id, interaction.pressed == node.id, interaction.focused == node.id}
			can_reuse := node.layout.reuse_place && state == cache.interaction
			cache.interaction = state
			if frame.canvas->begin_paint(&cache.span, can_reuse) {
				frame.paint_reused += 1
			} else {
				paint_node(node, interaction)
				frame.canvas->end_paint(&cache.span)
			}
		} else {
			paint_node(node, interaction)
		}
		if node.layout.scroll_limit > 0 {
			frame.canvas->set_clip(node.layout.clip)
			paint_scrollbar(node)
		}
	}
	if glass_end >= 0 { frame.canvas->end_glass() }
	frame.canvas->clear_clip()
	if node := frame.by_id[interaction.hovered]; node != nil && node.widget.hint != "" {
		paint_tooltip(frame, node)
	}
}

@(private)
divider_appearance :: proc(node:^View_Node($M), input:core.Interaction) -> (background, line:theme.Color, thickness:f32) {
	p := node.colors.colors
	style: Divider_Style
	if node.parent!=nil {
		if opt,ok:=node.parent.widget.split.?; ok { style=opt.divider }
	}
	hover := input.hovered==node.id
	background = p.hover if hover else p.canvas
	line = style.normal.? or_else p.border
	if hover { line = style.hover.? or_else line }
	if input.focused==node.id { line=p.focus }
	if input.pressed==node.id { line=style.dragging.? or_else p.focus }
	thickness = min(node.layout.bounds.w,style.thickness if style.thickness>0 else 2)
	return
}

@(private)
paint_node :: proc(node: ^View_Node($M), interaction: core.Interaction) {
	w := node.widget
	r := node.layout.bounds
	canvas := node.canvas
	tokens := node.colors
	p := tokens.colors
	if style,ok:=w.panel.?; ok {
		paint_panel(node,style)
	} else if w.glass_radius == nil {
		if color, explicit := w.background.?; explicit { fill(canvas, r, color) }
		else if w.kind == .Card { paint_shape(node,r, tokens.radius.lg, p.elevated) }
	}
	if w.paint != nil { w.paint(canvas, r, tokens, w.item_data) }
	size := font_size(node)
	ink := p.ink
	if custom, present := w.foreground.?; present { ink = custom }
	#partial switch w.kind {
	case .Text:
		if w.wrap {
			if w.line_height > 0 { _ = styled_lines(node, r, ink, true) }
			else { canvas->draw_wrapped(w.label, r, size, ink, w.face) }
		} else {
			offset := max(0, w.line_height - canvas->line_height(size,w.face)) / 2 if w.line_height > 0 else 0
			canvas->text(w.label, r.x, r.y + offset, size, ink, r.w, w.face)
		}
	case .Button, .Tab, .Checkbox, .Switch, .Radio, .Slider, .Text_Field, .Menu_Item:
		visual := theme.Visual{interaction.hovered == node.id, interaction.pressed == node.id,
			interaction.focused == node.id, w.selected, w.disabled, interaction.focused == node.id && interaction.focus_visible}
		look := theme.appearance(tokens, w.variant, visual)
		look.ink = w.foreground.? or_else look.ink
		edge, stroke := look.border, f32(1)
		if look.focus.a > 0 { edge, stroke = look.focus, 2 }
		if edge.a > 0 && look.fill.a > 0 {
			paint_shape(node,r, look.radius, edge)
			paint_shape(node,{r.x + stroke, r.y + stroke, r.w - stroke * 2, r.h - stroke * 2},
				max(0, look.radius - stroke), look.fill)
		} else {
			paint_shape(node,r, look.radius, look.fill)
			if edge.a > 0 { paint_shape(node,r,look.radius,edge,stroke) }
		}
		if w.kind == .Tab && w.selected { fill(canvas, {r.x, r.y + r.h - 2, r.w, 2}, p.focus) }
		paint_control_body(node, look, visual.focused && !visual.disabled)
	case .Badge:
		canvas->fill_rounded(r, tokens.radius.pill, p.hover)
		canvas->text(w.label, r.x + 8, r.y + (r.h-canvas->line_height(size,w.face))/2, size, ink, r.w - 16,w.face)
	case .Separator: fill(canvas, r, p.border)
	case .Divider:
		if w.paint!=nil { return }
		bg,line,width := divider_appearance(node,interaction)
		fill(canvas,r,bg)
		fill(canvas,{r.x+(r.w-width)/2,r.y,width,r.h},line)
	case .Progress: paint_track(node, false)
	}
}

@(private)
paint_control_body :: proc(node: ^View_Node($M), look: theme.Appearance, focused: bool) {
	w := node.widget
	if len(w.children) > 0 { return }
	r, p, canvas := node.layout.bounds, node.colors.colors, node.canvas
	size := font_size(node)
	if w.kind == .Text_Field { paint_field(node, focused); return }
	line := canvas->line_height(size, w.face)
	if has_icons(w.icons) {
		paint_control_icons(node, look.ink)
		return
	}
	x := r.x + max(8, (r.w - canvas->text_width(w.label, size, w.face)) / 2)
	label, ink := w.label, look.ink
	#partial switch w.kind {
	case .Menu_Item: x = r.x + 8
	case .Slider:
		paint_track(node, true)
		return
	case .Checkbox, .Radio, .Switch:
		width: f32 = 32 if w.kind == .Switch else 15
		mark := core.Rect{r.x + 8, r.y + (r.h - 15) / 2, width, 15}
		fill(canvas, mark, p.accent if w.selected else p.canvas)
		canvas->stroke_rect(mark, 1, p.border)
		if w.kind == .Switch {
			fill(canvas, {mark.x + (19 if w.selected else 2), mark.y + 2, 11, 11}, p.surface)
		} else if w.selected {
			fill(canvas, {mark.x + 4, mark.y + 4, 7, 7}, p.on_accent)
		}
		x = mark.x + width + 8
	}
	if w.key == SIDE_TOGGLE || (w.key == core.NAV_TRIGGER && w.display != "") {
		cx,cy := r.x+r.w/2,r.y+r.h/2
		canvas->stroke_rect({cx-9,cy-7,18,14},1.5,ink)
		canvas->fill({cx-3,cy-7,1.5,14},ink)
		return
	}
	if w.key == SIDE_COLLAPSE {
		symbol := Symbol{glyph=.Back if w.display=="«" else .Next,ink=ink}
		paint_symbol(canvas,{r.x+r.w/2-10,r.y+r.h/2-10,20,20},node.colors,&symbol)
		return
	}
	if w.display != "" {
		label = w.display
		x = r.x + max(2,(r.w-canvas->text_width(label,size,w.face))/2)
	}
	canvas->text(label, x, r.y + (r.h - line) / 2, size, ink, r.x + r.w - x - 6, w.face)
}

@(private)
paint_track :: proc(node: ^View_Node($M), thumb: bool) {
	r, p := node.layout.bounds, node.colors.colors
	h := min(8, r.h)
	w := max(0, r.w - (16 if thumb else 0))
	x := r.x + (8 if thumb else 0)
	y := r.y + (r.h - h) / 2
	value := w * clamp(node.widget.value, 0, 1)
	fill(node.canvas, {x, y, w, h}, p.border)
	fill(node.canvas, {x, y, value, h}, p.accent)
	if thumb { fill(node.canvas, {x + value - 6, y - 2, 12, h + 4}, p.focus) }
}

@(private)
paint_scrollbar :: proc(node: ^View_Node($M)) {
	r := node.layout.clip
	limit := node.layout.scroll_limit
	h := min(r.h, max(18, r.h * r.h / (r.h + limit)))
	y := r.y + (r.h - h) * node.layout.offset / limit
	color := node.colors.colors.muted
	color.a = 140
	fill(node.canvas, {r.x + r.w - 5, y, 3, h}, color)
}

@(private)
fill :: proc(canvas: ^Canvas, r: core.Rect, color: theme.Color) {
	if color.a > 0 { canvas->fill(r, color) }
}
