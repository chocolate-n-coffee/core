package layout

Sizing_Kind :: enum { Fit, Grow, Fixed, Percent }
Sizing :: struct {
	kind: Sizing_Kind,
	value: f32,
	minimum, maximum: f32,
}

fit :: proc(minimum: f32 = 0, maximum: f32 = 0) -> Sizing {
	return {.Fit, 0, minimum, maximum}
}

grow :: proc(weight: f32 = 1, minimum: f32 = 0, maximum: f32 = 0) -> Sizing {
	return {.Grow, weight, minimum, maximum}
}

fixed :: proc(size: f32) -> Sizing { return {kind = .Fixed, value = size} }
percent :: proc(fraction: f32) -> Sizing { return {kind = .Percent, value = fraction} }

Flow :: enum { Column, Row, Stack }
Alignment :: enum { Start, Center, End, Stretch }
Insets :: struct { left, top, right, bottom: f32 }
inset :: proc(all: f32) -> Insets { return {all, all, all, all} }

Box :: struct {
	width, height: Sizing,
	flow: Flow,
	align: Alignment,
	justify: Alignment,
	padding: Insets,
	gap: f32,
	clip, scroll: bool,
	aspect: f32,
}

// A negative width requests intrinsic width. A nonnegative width requests the
// height after wrapping at that width. Fixed dimensions skip measurement.
Measure_Box :: #type proc(user: rawptr, width: f32) -> Size
Layout_Node :: struct {
	box: Box,
	children: []^Layout_Node,
	measure: Measure_Box,
	arrange_width: proc(rawptr,f32),
	user: rawptr,
	offset: f32,

	bounds, clip: Rect,
	scroll_limit: f32,
	preferred: Size,
	// Set by the host only for immutable subtrees restored from a prior layout.
	reuse_measure, reuse_place: bool,
	inherited_clip: Rect,
}

layout :: proc(root: ^Layout_Node, viewport: Rect) {
	layout_clipped(root, viewport, viewport)
}

layout_clipped :: proc(root: ^Layout_Node, bounds, clip: Rect) {
	if root == nil { return }
	measure_layout(root, bounds.w)
	place_measured(root, bounds, clip)
}

// Position and available height do not affect intrinsic measurements.
// A change to width, children or content requires another measurement.
measure_layout :: proc(root: ^Layout_Node, width: f32) {
	if root == nil { return }
	layout_width_hint(root)
	layout_width(root, max(0, width))
	layout_height_hint(root)
}

place_measured :: proc(root: ^Layout_Node, bounds, clip: Rect) {
	if root == nil { return }
	if root.bounds.w != max(0, bounds.w) { measure_layout(root, bounds.w) }
	layout_place(root, {bounds.x, bounds.y, root.bounds.w, max(0, bounds.h)}, clip)
}

@(private)
bounded :: proc(value: f32, size: Sizing) -> f32 {
	low := max(0, size.minimum)
	return clamp(value, low, max(low, size.maximum)) if size.maximum > 0 else max(low, value)
}

@(private)
preferred_size :: proc(value: f32, sizing: Sizing) -> f32 {
	return bounded(sizing.value if sizing.kind == .Fixed else value, sizing)
}

@(private)
resolve_size :: proc(sizing: Sizing, preferred, available: f32, stretch := false) -> f32 {
	switch sizing.kind {
	case .Fixed: return bounded(sizing.value, sizing)
	case .Percent: return bounded(max(0, available) * max(0, sizing.value), sizing)
	case .Grow: return bounded(available, sizing)
	case .Fit: return bounded(available if stretch else min(preferred, available), sizing)
	}
	return 0
}

@(private)
layout_width_hint :: proc(node: ^Layout_Node) {
	if node.reuse_measure { return }
	width: f32
	if node.measure != nil && node.box.width.kind != .Fixed { width = node.measure(node.user, -1).w }
	children_width: f32
	for child in node.children {
		layout_width_hint(child)
		if node.box.flow == .Row { children_width += child.preferred.w }
		else { children_width = max(children_width, child.preferred.w) }
	}
	if node.box.flow == .Row { children_width += layout_gap(node) }
	p := node.box.padding
	node.preferred.w = preferred_size(max(width, children_width) + p.left + p.right, node.box.width)
}

@(private)
layout_gap :: proc(node: ^Layout_Node) -> f32 {
	return f32(max(0, len(node.children) - 1)) * max(0, node.box.gap)
}

@(private)
layout_width :: proc(node: ^Layout_Node, width: f32) {
	if node.reuse_measure && node.bounds.w == max(0, width) { return }
	node.reuse_measure, node.reuse_place = false, false
	node.bounds.w = max(0, width)
	p := node.box.padding
	inner := max(0, width - p.left - p.right)
	if node.arrange_width != nil { node.arrange_width(node.user,inner) }
	if node.box.flow == .Row {
		share := layout_share(node, inner, true)
		for child in node.children { layout_width(child, shared_size(child, inner, true, share)) }
		return
	}
	for child in node.children {
		layout_width(child, resolve_size(child.box.width, child.preferred.w, inner, node.box.align == .Stretch))
	}
}

@(private)
layout_height_hint :: proc(node: ^Layout_Node) {
	if node.reuse_measure { return }
	p := node.box.padding
	height: f32
	if node.measure != nil && node.box.height.kind != .Fixed {
		height = node.measure(node.user, max(0, node.bounds.w - p.left - p.right)).h
	}
	children_height: f32
	for child in node.children {
		layout_height_hint(child)
		if node.box.flow == .Column { children_height += child.preferred.h }
		else { children_height = max(children_height, child.preferred.h) }
	}
	if node.box.flow == .Column { children_height += layout_gap(node) }
	node.preferred.h = preferred_size(max(height, children_height) + p.top + p.bottom, node.box.height)
	if node.box.aspect > 0 { node.preferred.h = preferred_size(node.bounds.w / node.box.aspect, node.box.height) }
}

@(private)
Layout_Share :: struct { unit, shrink: f32 }

@(private)
layout_share :: proc(node: ^Layout_Node, available: f32, horizontal: bool) -> Layout_Share {
	used := layout_gap(node)
	shrinkable, weight: f32
	for child in node.children {
		sizing := child.box.width if horizontal else child.box.height
		preferred := child.preferred.w if horizontal else child.preferred.h
		#partial switch sizing.kind {
		case .Grow:
			weight += max(sizing.value, 0.001)
			used += bounded(0, sizing)
		case .Fit:
			used += preferred
			shrinkable += max(0, preferred - bounded(0, sizing))
		case:
			used += resolve_size(sizing, preferred, available)
		}
	}
	extra := max(0, available - used)
	unit := extra / weight if weight > 0 else 0
	// Redistribute space when a grow child hits its maximum. Each pass
	// accounts for children capped at the current per-weight allocation.
	for unit > 0 {
		remaining, open := extra, weight
		for child in node.children {
			sizing := child.box.width if horizontal else child.box.height
			if sizing.kind != .Grow || sizing.maximum <= 0 { continue }
			w := max(sizing.value, 0.001)
			cap := max(0, sizing.maximum - bounded(0, sizing))
			if unit * w <= cap { continue }
			remaining -= cap
			open -= w
		}
		if open <= 0 { break }
		next := remaining / open
		if next <= unit { break }
		unit = next
	}
	shrink := clamp((used - available) / shrinkable, 0, 1) if shrinkable > 0 else 0
	return {unit, shrink}
}

@(private)
shared_size :: proc(child: ^Layout_Node, available: f32, horizontal: bool, share: Layout_Share) -> f32 {
	sizing := child.box.width if horizontal else child.box.height
	preferred := child.preferred.w if horizontal else child.preferred.h
	minimum := bounded(0, sizing)
	#partial switch sizing.kind {
	case .Grow: return bounded(minimum + share.unit * max(sizing.value, 0.001), sizing)
	case .Fit: return max(minimum, preferred - (preferred - minimum) * share.shrink)
	case: return resolve_size(sizing, preferred, available)
	}
}

@(private)
alignment_offset :: proc(alignment: Alignment, available, size: f32) -> f32 {
	#partial switch alignment {
	case .Center: return max(0, available - size) / 2
	case .End: return max(0, available - size)
	case: return 0
	}
}

@(private)
layout_place :: proc(node: ^Layout_Node, bounds, inherited_clip: Rect) {
	if node.reuse_place && node.bounds == bounds && node.inherited_clip == inherited_clip { return }
	node.reuse_place = false
	node.inherited_clip = inherited_clip
	node.bounds = bounds
	node.clip = intersect(bounds, inherited_clip)
	clip := node.clip if node.box.clip || node.box.scroll else inherited_clip
	p := node.box.padding
	inner := Rect{bounds.x + p.left, bounds.y + p.top, max(0, bounds.w - p.left - p.right),
		max(0, bounds.h - p.top - p.bottom)}
	content_height := inner.h
	if node.box.scroll {
		content_height = max(inner.h, node.preferred.h - p.top - p.bottom)
		// A fixed viewport height must not limit the height of scroll content.
		if node.box.flow == .Column {
			natural := layout_gap(node)
			for child in node.children { natural += child.preferred.h }
			content_height = max(inner.h, natural)
		}
	}
	node.scroll_limit = content_height - inner.h
	offset := clamp(node.offset, 0, node.scroll_limit)
	vertical := node.box.flow == .Column
	share := layout_share(node, content_height, false) if vertical else {}
	total := layout_gap(node)
	for child in node.children {
		if vertical { total += shared_size(child, content_height, false, share) }
		else { total += child.bounds.w }
	}
	cursor := alignment_offset(node.box.justify, content_height if vertical else inner.w, total)
	for child in node.children {
		w := child.bounds.w
		h := shared_size(child, content_height, false, share) if vertical else
			resolve_size(child.box.height, child.preferred.h, content_height, node.box.align == .Stretch)
		x := inner.x + (cursor if node.box.flow == .Row else alignment_offset(node.box.align, inner.w, w))
		y := inner.y - offset + (cursor if vertical else alignment_offset(node.box.align, content_height, h))
		layout_place(child, {x, y, w, h}, clip)
		cursor += (h if vertical else w) + max(0, node.box.gap)
	}
}
