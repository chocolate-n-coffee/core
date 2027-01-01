package application

import theme "cnc:cnc_theme"
import nav "cnc:domain/navigation"
import core "cnc:cnc_core"
import state "cnc:cnc_state"

// Keep one transition per animated property. The clock belongs to the window.
Transition :: struct {
	from, target, value: f32,
	start, duration: u64,
	curve: Curve,
	initialized, running: bool,
}

retarget :: proc(a: ^Transition, clock: Clock, target: f32, duration: u64, curve := Curve.Smooth) -> f32 {
	if !a.initialized || duration == 0 || clock.reduced_motion {
		a^ = {initialized=true, value=target, target=target}
		return target
	}
	if a.running {
		a.value = transition(clock,a.start,a.duration,a.from,a.target,a.curve)
		if clock.now_ms >= a.start && clock.now_ms-a.start >= a.duration { a.running = false }
	}
	if a.target != target {
		a.start, a.from, a.target = clock.now_ms, a.value, target
		a.duration, a.curve, a.running = duration, curve, a.value != target
	}
	return a.value
}

Scroll_Metrics :: struct { offset, viewport, remaining: f32 }
Scroll_Jump :: enum { None, Start, End, Item }
Scroll_Handle :: struct {
	metrics: Scroll_Metrics,
	on_change: proc(Scroll_Metrics),
	revision: u64,
	anchor, item: core.ID,
	anchor_y: f32,
	jump: Scroll_Jump,
	preserve_anchor, stick_to_end: bool,
}

jump_scroll :: proc(handle: ^Scroll_Handle, jump: Scroll_Jump, item: core.ID = 0) {
	handle.jump,handle.item = jump,item
}

@(private)
update_scroll :: proc(frame: ^Frame($M), index: int) {
	n := frame.nodes[index]
	h := n.widget.scroll_handle
	l := &n.layout
	if h == nil || !l.box.scroll { return }
	p := l.box.padding
	top := l.bounds.y+p.top
	height := max(0,l.bounds.h-p.top-p.bottom)
	original := clamp(l.offset,0,l.scroll_limit)
	next := original
	rows := frame.nodes[index+1:n.subtree_end]
	// User scrolling takes priority over a previous anchor or sticky bottom.
	unchanged := h.revision == 0 || l.offset == h.metrics.offset
	target: core.ID
	delta: f32
	switch h.jump {
	case .Start: next = 0
	case .End: next = l.scroll_limit
	case .Item: target = h.item
	case .None:
		if unchanged && h.stick_to_end && h.metrics.remaining <= 0.5 { next = l.scroll_limit }
		else if unchanged && h.preserve_anchor { target,delta = h.anchor,h.anchor_y }
	}
	if target != 0 {
		for row in rows {
			if row.widget.key == target {
				next += row.layout.bounds.y-top-delta
				break
			}
		}
	}
	h.jump = .None
	l.offset = clamp(next,0,l.scroll_limit)
	if original != l.offset {
		l.reuse_place = false
		core.place_measured(l,l.bounds,l.inherited_clip)
	}
	h.anchor = 0
	for row in rows {
		if row.widget.key != 0 && row.layout.clip.h>0 && row.layout.clip.w>0 && row.layout.bounds.y+row.layout.bounds.h>top {
			h.anchor,h.anchor_y = row.widget.key,row.layout.bounds.y-top
			break
		}
	}
	metrics := Scroll_Metrics{l.offset,height,l.scroll_limit-l.offset}
	if h.revision==0 || h.metrics!=metrics {
		h.metrics = metrics
		h.revision += 1
		if h.on_change!=nil { h.on_change(metrics) }
		frame.refresh = true
	}
}

Focus_Result :: enum { Idle, Pending, Focused, Unavailable }
Focus_Handle :: struct {
	key, requested: core.ID,
	result: Focus_Result,
	on_change: proc(core.ID),
	revision: u64,
}

request_focus :: proc(h: ^Focus_Handle, key: core.ID) {
	h.requested,h.result = key,.Pending
}

Row_Interaction :: struct {
	hovered, focus_within: bool,
	revision: u64,
	on_change: proc(hovered, focus_within:bool),
}

@(private)
update_row :: proc(h: ^Row_Interaction, hovered, focused: bool) -> bool {
	if h.hovered==hovered && h.focus_within==focused { return false }
	h.hovered,h.focus_within = hovered,focused
	h.revision+=1
	if h.on_change!=nil { h.on_change(hovered,focused) }
	return true
}

@(private)
sync_workspace :: proc(s:^Session($M), root:Widget(M)) {
	f := &s.frame
	input := &s.navigation.scene.interaction
	// Navigation owns the outer modal. Keep one return target for each deeper layer.
	depth := f.modal_depth
	old := len(s.modal_history)
	for len(s.modal_history)<depth { append(&s.modal_history,input^) }
	candidate: core.Interaction
	if old>depth {
		candidate = s.modal_history[depth]
		resize(&s.modal_history,depth)
	}
	previous := input.focused
	nav.sync_focus(&s.navigation, f.controls[:], f.modal, f.scaffold, &f.shell)
	if old>depth {
		if c,ok := core.lookup(f.controls[:],candidate.focused); ok && core.focusable(c) { input.focused, input.focus_visible = candidate.focused, candidate.focus_visible }
		else { input.focused = core.next_focus(f.controls[:],0,false) }
	}
	// Scrolling an editor out of view must not blur it. Explicitly hidden
	// panes and disabled or removed controls still go through reconciliation.
	if old==depth && previous!=0 && input.focused!=previous {
		for c in f.controls {
			if c.id!=previous || c.disabled || c.bounds.w<=0 || c.bounds.h<=0 { continue }
			for a:=f.by_id[previous]; a!=nil; a=a.parent {
				if a.widget.scroll_handle!=nil && a.layout.clip.w>0 && a.layout.clip.h>0 {
					input.focused=previous
					break
				}
			}
		}
	}
	h := root.focus_handle
	force_focus := old!=depth
	if h != nil && h.result == .Pending {
		h.result = .Unavailable
		for c in f.controls {
			n := f.by_id[c.id]
			if n!=nil && h.requested!=0 && n.widget.key==h.requested && core.focusable(c) {
				input.focused,h.result = c.id,.Focused
				force_focus=true
				break
			}
		}
		f.refresh = true
	}
	focused := f.by_id[input.focused]
	if h!=nil {
		key := focused.widget.key if focused!=nil else core.ID(0)
		if h.key!=key {
			h.key=key
			h.revision+=1
			f.refresh=true
			if h.on_change!=nil { h.on_change(key) }
		}
	}
	for handle in s.observed { s.observed[handle] = false }
	for n,i in f.nodes {
		n.widget.has_focus = n.id==input.focused
		n.widget.move_focus = n.widget.has_focus && force_focus
		if row := n.widget.row_interaction; row!=nil {
			s.observed[row] = true
			inside := false
			for a:=focused; a!=nil; a=a.parent {
				if a==n { inside=true; break }
			}
			hover := s.pointer_valid && i>=f.modal_layer && core.contains(n.layout.clip,s.pointer_x,s.pointer_y)
			if update_row(row,hover,inside) { f.refresh=true }
		}
	}
	stale:=make([dynamic]^Row_Interaction,f.allocator)
	for handle,active in s.observed {
		if !active {
			if update_row(handle,false,false) { f.refresh=true }
			append(&stale,handle)
		}
	}
	for handle in stale { delete_key(&s.observed,handle) }
}

Split_Mode :: enum { Normal, Collapse_Left, Collapse_Right, Maximize_Left, Maximize_Right }
Divider_Style :: struct {
	hit_width, thickness: f32,
	normal, hover, dragging: Maybe(theme.Color),
	paint: Paint,
	data: rawptr,
}

Split_Options :: struct {
	divider: Divider_Style,
	min_left, max_left, min_right, max_right: f32,
	mode: Split_Mode,
}

split_sizes :: proc(width, ratio: f32, limits: Split_Options) -> (left, divider, right: f32) {
	width := max(0,width)
	switch limits.mode {
	case .Collapse_Left,.Maximize_Right: return 0,0,width
	case .Collapse_Right,.Maximize_Left: return width,0,0
	case .Normal:
	}
	divider = min(width,limits.divider.hit_width if limits.divider.hit_width>0 else 9)
	room := width-divider
	a,b := max(0,limits.min_left),max(0,limits.min_right)
	if a+b>room {
		left = room*(a/(a+b))
		return left,divider,room-left
	}
	lo,hi := a,room-b
	if limits.max_right>0 { lo=max(lo,room-max(b,limits.max_right)) }
	if limits.max_left>0 { hi=min(hi,max(a,limits.max_left)) }
	// If both maxima fit with room to spare, leave unused space at the end.
	left = clamp(room*ratio,min(lo,hi),hi)
	right = room-left
	if limits.max_right>0 { right=min(right,max(b,limits.max_right)) }
	return
}

@(private)
size_split :: proc($M:typeid) -> proc(rawptr,f32) {
	return proc(user:rawptr,width:f32) {
		n := cast(^View_Node(M))user
		children := n.layout.children
		bar := cast(^View_Node(M))children[1].user
		left,d,right := split_sizes(width,n.widget.value,n.widget.split.?)
		children[0].box.width,children[1].box.width,children[2].box.width = core.fixed(left),core.fixed(d),core.fixed(right)
		bar.widget.value = left/max(1,width-d)
	}
}

@(private)
resize_value :: proc(n:^View_Node($M), raw:f32) -> f32 {
	if n.widget.kind==.Divider && n.parent!=nil {
		if opt,ok:=n.parent.widget.split.?; ok {
			width:=n.parent.layout.bounds.w
			left,d,_:=split_sizes(width,raw,opt)
			return left/max(1,width-d)
		}
	}
	return clamp(raw,0,1)
}

// The caller owns the filtered order. Only a stable key survives the frame.
Selection :: struct { active: core.ID }

@(private)
Suggestion_List :: struct($M:typeid) {
	state: ^Selection,
	items: []Choice(M),
	dismiss: M,
	menu, active: core.ID,
}

select_choice :: proc(sel:^Selection, choices:[]Choice($M), direction:int = 0) -> int {
	start := -1
	for c,i in choices {
		if !c.disabled && c.key!=0 && c.key==sel.active { start=i; break }
	}
	if start>=0 && direction==0 { return start }
	if start<0 && direction<0 { start=0 }
	for step in 1..=len(choices) {
		i := (start+len(choices)+(step if direction>=0 else -step))%len(choices)
		if !choices[i].disabled && choices[i].key!=0 {
			sel.active=choices[i].key
			return i
		}
	}
	sel.active=0
	return -1
}

Suggestion_Parts :: struct($M:typeid) {
	field, results: Widget(M),
}

suggestions :: proc(ctx:^Build_Context($M), field:Widget(M), choices:[]Choice(M), selection:^Selection,
	dismiss:M, max_height:f32=160) -> Widget(M) {
	parts := suggestion_parts(ctx,field,choices,selection,dismiss,max_height)
	return column(ctx,{parts.field,parts.results},4,align=.Stretch)
}

suggestion_parts :: proc(ctx:^Build_Context($M), field:Widget(M), choices:[]Choice(M), selection:^Selection,
	dismiss:M, max_height:f32=160) -> Suggestion_Parts(M) {
	list := new(Suggestion_List(M),ctx.allocator)
	items := make([]Choice(M),len(choices),ctx.allocator)
	copy(items,choices)
	list^ = {state=selection,items=items,dismiss=dismiss}
	index := select_choice(selection,items)
	for &item,i in items { item.selected=i==index; item.disabled ||= item.key==0 }
	input := field
	input.suggestions=list
	results := menu(ctx,items)
	results.box.height=core.fit(0,max_height)
	results.suggestions=list
	for &child in results.children { child.suggestions=list }
	return {input,results}
}

@(private)
suggestion_key :: proc(s:^Session($M), n:^View_Node(M), key:core.Key) -> bool {
	if n==nil || n.edit==nil || n.widget.suggestions==nil || n.widget.disabled { return false }
	list := n.widget.suggestions
	if core.text_edit_composition(&n.edit.edit).text!="" { return false }
	#partial switch key {
	case .Up,.Down:
		_ = select_choice(list.state,list.items,1 if key==.Down else -1)
	case .Enter:
		i := select_choice(list.state,list.items)
		if i>=0 { _ = state.send(s.ref,list.items[i].message) }
	case .Escape: _ = state.send(s.ref,list.dismiss)
	case: return false
	}
	return true
}

@(private)
register_suggestions :: proc(n:^View_Node($M)) {
	list:=n.widget.suggestions
	if !n.layout.box.scroll { return }
	list.menu=n.id
	l:=&n.layout
	for child in l.children {
		item:=cast(^View_Node(M))child.user
		if !item.widget.selected { continue }
		list.active=item.id
		top:=child.bounds.y-l.bounds.y
		delta:=min(0,top)+max(0,top+child.bounds.h-l.bounds.h)
		if delta!=0 {
			l.offset=clamp(clamp(l.offset,0,l.scroll_limit)+delta,0,l.scroll_limit)
			l.reuse_place=false
			core.place_measured(l,l.bounds,l.inherited_clip)
		}
		break
	}
}

// DOM focus changes are already resolved by the browser. Only accept controls
// in the current modal scope, including keyboard navigation and touch.
surface_focus :: proc(s:^Session($M), id:core.ID) -> bool {
	if id!=0 {
		c,ok:=core.lookup(s.frame.controls[:],id)
		if !ok || !core.focusable(c) { return false }
	}
	input:=&s.navigation.scene.interaction
	if input.focused==id { return false }
	input.focused=id
	return true
}
