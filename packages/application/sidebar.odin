package application

import "core:strings"
import core "cnc:cnc_core"
import layout "cnc:domain/layout"

Sidebar_Options :: layout.Sidebar_Options
Sidebar_Detail :: struct {
	icon, compact_icon, group, badge: string,
	depth: int,
}

@(private)
Sidebar_Spec :: struct($M: typeid) {
	options: Sidebar_Options,
	list: Widget(M),
	icons: []string,
	compact: Maybe(Widget(M)),
}

@(private)
Sidebar_Runtime :: struct {
	state: layout.Sidebar_State,
	geometry: layout.Sidebar_Layout,
	dragging, animating, pending: bool,
	origin, drag_width, from, width: f32,
	started, lead_ms: u64,
	scroll: core.ID,
}

@(private)
SIDE_TOGGLE :: core.ID(0xffff_ffff_ffff_ff20)
@(private)
SIDE_COLLAPSE :: core.ID(0xffff_ffff_ffff_ff21)
@(private)
SIDE_RESIZE :: core.ID(0xffff_ffff_ffff_ff22)

// The caller owns scrolling inside content and the optional compact rail.
sidebar_container :: proc(ctx:^Build_Context($M), content:Widget(M), header:Maybe(Widget(M))=nil,
	footer:Maybe(Widget(M))=nil, compact:Maybe(Widget(M))=nil, options:Sidebar_Options={}) -> Widget(M) {
	children := make([dynamic]Widget(M),0,3,ctx.allocator)
	if head,ok:=header.?; ok { append(&children,head) }
	append(&children,expanded(content))
	if foot,ok:=footer.?; ok { append(&children,foot) }
	result := surface(column(ctx,children[:],ctx.theme.space.sm,align=.Stretch),ctx.theme.colors.sidebar)
	spec := new(Sidebar_Spec(M),ctx.allocator)
	spec.options,spec.compact = options,compact
	if compact==nil { spec.options.collapsible=false }
	result.sidebar=spec
	return result
}

sidebar :: proc(ctx: ^Build_Context($M), title: string, entries: []Choice(M), key: core.ID = 0,
	options: Sidebar_Options = {}, header: Maybe(Widget(M)) = nil, details: []Sidebar_Detail = nil) -> Widget(M) {
	full := make([dynamic]Widget(M),0,len(entries),ctx.allocator)
	icons := make([]string,len(details),ctx.allocator)
	for entry,i in entries {
		d := Sidebar_Detail{}
		if i < len(details) { d = details[i] }
		if d.group != "" { append(&full, typography(ctx,d.group,.Caption)) }
		item := button(ctx,entry.label,entry.message,entry.key,.Ghost,entry.selected,entry.disabled,true)
		item.kind = .Menu_Item
		compact := d.compact_icon if d.compact_icon != "" else d.icon
		if compact != "" { icons[i] = strings.clone(compact,ctx.allocator) }
		if d.icon != "" || d.depth > 0 || d.badge != "" {
			line := make([dynamic]Widget(M),ctx.allocator)
			if d.icon != "" { append(&line,text(ctx,d.icon)) }
			append(&line,sized(text(ctx,entry.label),core.grow()))
			if d.badge != "" { append(&line,badge(ctx,d.badge)) }
			body := row(ctx,line[:],ctx.theme.space.sm)
			body.box.padding = {8+f32(clamp(d.depth,0,8))*12,0,8,0}
			item.children = children_in(ctx,{body})
		}
		append(&full,item)
	}
	t := ctx.theme
	// Explicit identity keeps offsets stable when the header disappears.
	list := scroll_view(ctx,column(ctx,full[:],t.space.xs,align=.Stretch),key if key != 0 else 1)
	children := make([dynamic]Widget(M),ctx.allocator)
	if head,ok := header.?; ok { append(&children,head) }
	append(&children,typography(ctx,title,.Caption),list)
	result := surface(column(ctx,children[:],t.space.sm,core.inset(t.space.md),.Stretch),t.colors.sidebar)
	spec := new(Sidebar_Spec(M),ctx.allocator)
	spec.options,spec.list,spec.icons = options,list,icons
	result.sidebar = spec
	return result
}

// Build the compact menu only when it is visible. The paint override
// leaves each full label available to accessibility and automation.
@(private)
sidebar_rail :: proc(ctx: ^Build_Context($M), spec: ^Sidebar_Spec(M)) -> Widget(M) {
	t := ctx.theme
	if rail,ok:=spec.compact.?; ok { return rail }
	items := spec.list.children[0].children
	icons := make([dynamic]Widget(M),0,len(items),ctx.allocator)
	for item in items {
		if item.kind != .Menu_Item { continue }
		button := item
		button.children = nil
		button.hint = button.label
		if len(icons) < len(spec.icons) { button.display = spec.icons[len(icons)] }
		if button.display == "" {
			button.display = button.label
			for _,i in button.label {
				if i > 0 { button.display = button.label[:i]; break }
			}
		}
		append(&icons,button)
	}
	rail := scroll_view(ctx,column(ctx,icons[:],t.space.xs,align=.Stretch),spec.list.key)
	return surface(column(ctx,{rail},padding=core.inset(t.space.xs),align=.Stretch),t.colors.sidebar)
}

@(private)
sidebar_chrome :: proc($M:typeid,label,icon:string,id:core.ID) -> Widget(M) {
	w := chrome_button(M,label,id,false)
	w.display,w.hint = icon,label
	w.box.width = core.fixed(38)
	return w
}

@(private)
sidebar_panel :: proc(ctx: ^Build_Context($M), original: Widget(M), s: ^Sidebar_Runtime, content_min: f32) -> Widget(M) {
	g := layout.sidebar_layout(s.state,original.sidebar.options,ctx.viewport.w,content_min)
	s.geometry = g
	// Start at the next draw. An idle window's previous frame clock can
	// predate the input by seconds.
	if s.pending {
		s.started,s.animating,s.pending = ctx.clock.now_ms,true,false
	}
	if g.drawer || ctx.clock.reduced_motion { s.animating = false }
	if !g.resizable { s.dragging = false }
	s.width = g.width
	if s.animating {
		// Sample the position for the upcoming refresh. Drawing the old
		// width on the first frame adds a full refresh of input latency.
		sample := ctx.clock
		sample.now_ms += min(s.lead_ms, 17)
		s.width = transition(sample,s.started,144,s.from,g.width)
		s.animating = s.width != g.width
	}
	content := original
	if g.collapsed { content = sidebar_rail(ctx,original.sidebar) }
	content.sidebar = nil
	if original.glass_radius != nil {
		content.background = nil
		content.glass_radius = nil
	}
	divider := Widget(M){}
	if g.resizable && !s.animating {
		divider = {kind=.Divider,key=SIDE_RESIZE,label="Resize sidebar",hint="Drag to resize · Double-click to reset",
			box={width=core.fixed(8),height=core.grow()}}
	}
	panel := expanded(content)
	if s.animating && !g.collapsed {
		// Reveal the expanded menu through the scaffold clip. Reflowing it
		// at each intermediate width wraps headings and rerasterizes labels.
		gutter: f32 = 8 if (original.sidebar.options.resizable.? or_else true) else 0
		panel.box.width = core.fixed(g.expanded-gutter)
	}
	result := surface(row(ctx,{panel,divider},align=.Stretch),ctx.theme.colors.sidebar)
	if radius, ok := original.glass_radius.?; ok { return glass(ctx,result,radius) }
	return result
}

@(private)
sidebar_change :: proc(session: ^Session($M), action: core.ID) -> bool {
	s := &session.sidebar
	scene := &session.navigation.scene
	if !session.frame.has_sidebar || session.frame.modal { return false }
	if s.geometry.drawer {
		if action != SIDE_TOGGLE { return false }
		if scene.drawer == .Navigation { core.close_drawer(scene) }
		else { scene.drawer,scene.restore = .Navigation,.Navigation }
		return true
	}
	switch action {
	case SIDE_COLLAPSE:
		if !s.geometry.collapsible || s.state.hidden { return false }
		s.state.collapsed = !s.state.collapsed
	case SIDE_TOGGLE:
		s.state.hidden = !s.state.hidden
		if s.state.hidden && scene.focus_zone == .Navigation {
			scene.interaction = {focused=SIDE_TOGGLE}
			scene.focus_zone = .Chrome
		}
	case: return false
	}
	s.dragging = false
	s.from,s.pending = s.width,true
	return true
}

@(private)
sidebar_native :: proc(session: ^Session($M), event: core.Native_Event) -> bool {
	s := &session.sidebar
	f := &session.frame
	if !f.has_sidebar || f.modal { s.dragging=false; return false }
	scene := &session.navigation.scene
	#partial switch event.kind {
	case .Focus_Lost,.Pointer_Up: s.dragging = false
	case .Pointer_Down:
		if event.button != .Left || !s.geometry.resizable { return false }
		if core.hit(f.controls[:],event.x,event.y).id != SIDE_RESIZE { return false }
		scene.interaction = {focused=SIDE_RESIZE}
		scene.focus_zone = .Navigation
		s.animating,s.pending = false,false
		s.dragging = event.clicks < 2
		s.origin,s.drag_width = event.x,s.width
		if !s.dragging { s.state.width = 0 }
		return true
	case .Pointer_Move:
		if s.dragging && .Left in event.buttons && s.geometry.resizable {
			s.state.width = clamp(s.drag_width+event.x-s.origin,160,s.geometry.maximum)
			return true
		}
	case .Key_Down:
		if event.keycode == 'b' && event.modifiers - {.Caps_Lock,.Num_Lock} == {.Super} {
			return event.repeat || sidebar_change(session,SIDE_TOGGLE)
		}
		if scene.interaction.focused == SIDE_RESIZE && s.geometry.resizable {
			#partial switch event.key {
			case .Left: s.state.width = max(160,s.width-8)
			case .Right: s.state.width = min(s.geometry.maximum,s.width+8)
			case .Home: s.state.width = 0
			case: return false
			}
			s.animating,s.pending = false,false
			return true
		}
	}
	return false
}
