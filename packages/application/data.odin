package application

import "core:fmt"
import "core:math"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Table_Column :: struct($M: typeid) { title: string, weight: f32, sort: Maybe(M) }
Table_Row :: struct { cells: []string, key: core.ID }

table :: proc(ctx: ^Build_Context($M), columns: []Table_Column(M), rows: []Table_Row) -> Widget(M) {
	lines := make([]Widget(M), len(rows) + 1, ctx.allocator)
	head := make([]Widget(M), len(columns), ctx.allocator)
	for col, i in columns {
		cell := text(ctx, col.title, color = ctx.theme.colors.muted)
		if sort, sortable := col.sort.?; sortable { cell = button(ctx, col.title, sort, variant = .Ghost) }
		head[i] = expanded(padding(ctx, ctx.theme.space.xs, cell), weight = max(1, col.weight))
	}
	lines[0] = sized(surface(row(ctx, head), ctx.theme.colors.hover), core.grow(), core.fixed(36))
	for item, index in rows {
		line := data_line(ctx, columns, item, index)
		lines[index + 1] = line
	}
	return column(ctx, lines, gap = 1, align = .Stretch)
}

// Keep data alive through layout. The builder runs only for rows that overlap
// the clipped viewport, and each row is fixed to item_height logical units.
virtual_list :: proc(ctx: ^Build_Context($M), count: int, item_height: f32,
	build: proc(^Build_Context(M), int, rawptr) -> Widget(M), data: rawptr = nil, key: core.ID = 0) -> Widget(M) {
	stride := max(1, item_height)
	count := max(0, count)
	space := Widget(M){kind = .Container, box = {height = core.fixed(f32(count) * stride)}}
	node := scroll_view(ctx, space, key)
	node.kind, node.item_count, node.item_height = .Virtual_List, count, stride
	node.item, node.item_data = build, data
	return node
}

// Opt in only for pure builders. Each revision describes all inputs to a
// group of rows, including bindings. Retained output must own its data.
tiled_list :: proc(ctx: ^Build_Context($M), count: int, item_height: f32,
	build: proc(^Build_Context(M), int, rawptr) -> Widget(M),
	revision: proc(first, count: int, data: rawptr) -> u64, data: rawptr = nil, key: core.ID = 0) -> Widget(M) {
	node := virtual_list(ctx,count,item_height,build,data,key)
	node.tile_revision = revision
	return node
}

@(private)
TILE_ROWS :: 8

@(private)
build_tile :: proc($M:typeid) -> proc(Row_Source(M), ^Build_Context(M)) -> Widget(M) {
	return proc(source: Row_Source(M), c: ^Build_Context(M)) -> Widget(M) {
		w := source.list
		rows := make([]Widget(M),min(TILE_ROWS,w.item_count-source.index),c.allocator)
		for &row,i in rows { row = w.item(c,source.index+i,w.item_data) }
		return Widget(M){children=rows}
	}
}

@(private)
materialize_rows :: proc(frame: ^Frame($M), node: ^View_Node(M)) {
	w, rect, clip := node.widget, node.layout.bounds, node.layout.clip
	if w.item == nil || clip.h <= 0 || clip.w <= 0 { return }
	stride := w.item_height
	start := clamp(int(math.floor((clip.y - rect.y + node.layout.offset) / stride)), 0, w.item_count)
	end := clamp(int(math.ceil((clip.y + clip.h - rect.y + node.layout.offset) / stride)), start, w.item_count)
	ctx := Build_Context(M){frame.allocator, clip, node.colors^, frame.clock, nil}
	if w.heights != nil {
		ctx.scene = frame.rows
		start = core.sum_seek(w.heights, f64(clip.y - rect.y + node.layout.offset))
		end = w.item_count
	}
	tile: Widget(M)
	for index in start..<end {
		y := rect.y + f32(f64(index) * f64(stride) - f64(node.layout.offset))
		row: Widget(M)
		cache: ^Node_Cache
		if w.heights != nil {
			top := core.sum_prefix(w.heights,index)
			y = rect.y + f32(top - f64(node.layout.offset))
			if y >= clip.y + clip.h { break }
			stride = f32(core.sum_prefix(w.heights,index+1) - top)
			if stride <= 0 { continue }
			id := node_id(node.id, 0, index, .Virtual_List)
			row = retained(&ctx, id, {u64(node.id),u64(index),w.revision,w.heights.revision,u64(transmute(uintptr)w.item)},
				Row_Source(M){&w,index}, build_row(M))
		} else if w.tile_revision != nil && frame.rows != nil {
			first := index - index%TILE_ROWS
			if index == start || first == index {
				ctx.scene = frame.rows
				n := min(TILE_ROWS,w.item_count-first)
				revision := w.tile_revision(first,n,w.item_data)
				id := node_id(node.id,0,first,.Virtual_List)
				tile = retained(&ctx,id,{u64(node.id),u64(first),u64(n),revision,u64(transmute(uintptr)w.item),u64(transmute(u32)stride)},
					Row_Source(M){&w,first},build_tile(M))
			}
			row = tile.children[index-first]
			if tile.retention != nil {
				cache = &tile.retention.children[index-first]
			}
		} else { row = w.item(&ctx, index, w.item_data) }
		// Reuse intrinsic sizes during scrolling. Placement checks absolute
		// bounds and clipping separately before paint spans can be replayed.
		valid := cache != nil && cache.measured && cache.scale == frame.canvas.scale &&
		         cache.interactive == node.interactive
		entry := build_node(frame, row, node.colors, node.zone, node.id, index + 1, node.interactive, cache, valid)
		entry.parent = node
		core.layout_clipped(&entry.layout, {rect.x, y, rect.w, stride}, clip)
	}
}

Tree_Item :: struct($M: typeid) {
	label: string,
	key: core.ID,
	activate: M,
	expanded, selected, disabled: bool,
	children: []Tree_Item(M),
}

tree :: proc(ctx: ^Build_Context($M), entries: []Tree_Item(M)) -> Widget(M) {
	items := make([]Widget(M), len(entries), ctx.allocator)
	for entry, i in entries {
		prefix := "  "
		if len(entry.children) > 0 { prefix = "▾  " if entry.expanded else "▸  " }
		label := fmt.aprintf("%s%s", prefix, entry.label, allocator = ctx.allocator)
		node := button(ctx, label, entry.activate, key = entry.key, variant = .Ghost,
			selected = entry.selected, disabled = entry.disabled)
		node.box.width = core.grow()
		branch := Widget(M){}
		if len(entry.children) > 0 && entry.expanded { branch = tree(ctx, entry.children) }
		branch.box.padding.left = ctx.theme.space.md
		node = column(ctx, {node, branch}, gap = ctx.theme.space.xs, align = .Stretch)
		node.key = entry.key
		items[i] = node
	}
	return column(ctx, items, gap = ctx.theme.space.xs, align = .Stretch)
}

split_pane :: proc(ctx: ^Build_Context($M), left, right: Widget(M), ratio: f32,
	on_resize: proc(f32) -> M, key: core.ID = 0, options: Maybe(Split_Options) = nil) -> Widget(M) {
	position := clamp(ratio, 0.05, 0.95)
	divider := Widget(M){kind = .Divider, key = key, value = position, step = 0.05, on_value = on_resize,
		box = {width = core.fixed(9), height = core.grow()}}
	panes := row(ctx, {expanded(left, position), divider, expanded(right, 1 - position)}, align = .Stretch)
	if limits,ok:=options.?; ok {
		panes.children[1].paint,panes.children[1].item_data = limits.divider.paint,limits.divider.data
		panes.split,panes.value = limits,clamp(ratio,0,1)
		for &child in panes.children { child.box.clip = true }
		if limits.mode != .Normal {
			panes.children[1].disabled = true
			panes.children[1].on_value = nil
			hidden := 0 if limits.mode==.Collapse_Left || limits.mode==.Maximize_Right else 2
			panes.children[hidden].disabled = true
		}
	}
	return panes
}

Date :: struct {year, month, day: int}

calendar :: proc(ctx: ^Build_Context($M), month: Date, selection: Date, choose: proc(Date) -> M,
	navigate: proc(Date) -> M) -> Widget(M) {
	month := month
	month.year = clamp(month.year, 1, 9999)
	month.month = clamp(month.month, 1, 12)
	month.day = 1
	names := [12]string{"January", "February", "March", "April", "May", "June", "July", "August",
		"September", "October", "November", "December"}
	days := [12]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	if month.year % 4 == 0 && (month.year % 100 != 0 || month.year % 400 == 0) { days[1] = 29 }
	first := calendar_weekday(month)
	lines: [8]Widget(M)
	title := fmt.aprintf("%s %d", names[month.month - 1], month.year, allocator = ctx.allocator)
	lines[0] = row(ctx, {
		button(ctx, "‹", navigate(calendar_adjacent(month, -1)), disabled = month.year == 1 && month.month == 1),
		sized(text(ctx, title), core.grow()),
		button(ctx, "›", navigate(calendar_adjacent(month, 1)), disabled = month.year == 9999 && month.month == 12),
	}, gap = ctx.theme.space.sm)
	weekdays: [7]Widget(M)
	for label, i in ([7]string{"Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"}) {
		weekdays[i] = sized(text(ctx, label, color = ctx.theme.colors.muted), core.grow())
	}
	lines[1] = row(ctx, weekdays[:], gap = 2)
	for week in 0..<6 {
		weekdays = {}
		for column in 0..<7 {
			day := week * 7 + column + 1 - first
			cell := Widget(M){kind = .Container}
			if day >= 1 && day <= days[month.month - 1] {
				value := Date{month.year, month.month, day}
				label := fmt.aprintf("%d", day, allocator = ctx.allocator)
				cell = button(ctx, label, choose(value), key = core.ID(day), variant = .Ghost, selected = value == selection)
			}
			weekdays[column] = sized(cell, core.grow(), core.fixed(30))
		}
		lines[week + 2] = row(ctx, weekdays[:], gap = 2)
	}
	result := card(ctx, lines[:])
	result.box.align = .Stretch
	return result
}

@(private)
calendar_weekday :: proc(date: Date) -> int {
	offsets := [12]int{0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4}
	y := date.year - (1 if date.month < 3 else 0)
	return (y + y/4 - y/100 + y/400 + offsets[date.month - 1] + date.day) % 7
}

@(private)
calendar_adjacent :: proc(date: Date, delta: int) -> Date {
	month := clamp((date.year - 1) * 12 + date.month - 1 + delta, 0, 9999 * 12 - 1)
	return {month / 12 + 1, month % 12 + 1, 1}
}

date_picker :: proc(ctx: ^Build_Context($M), trigger: Widget(M), month, selection: Date,
	choose, navigate: proc(Date) -> M, open: bool, on_dismiss: M) -> Widget(M) {
	content := calendar(ctx, month, selection, choose, navigate)
	content.box.width.minimum = 320
	return popover(ctx, trigger, content, open, on_dismiss)
}

Swatch :: struct { name: string, color: theme.Color }

color_picker :: proc(ctx: ^Build_Context($M), colors: []Swatch, selected: theme.Color,
	choose: proc(theme.Color) -> M) -> Widget(M) {
	items := make([]Widget(M), len(colors), ctx.allocator)
	for swatch, i in colors {
		sample := surface(Widget(M){kind = .Container, box = {width = core.fixed(22), height = core.fixed(22)}}, swatch.color)
		label := row(ctx, {sample, text(ctx, swatch.name)}, gap = ctx.theme.space.sm)
		entry := button(ctx, swatch.name, choose(swatch.color), selected = swatch.color == selected, children = {label})
		entry.box.padding = core.inset(5)
		items[i] = entry
	}
	return column(ctx, items, gap = ctx.theme.space.xs, align = .Stretch)
}


@(private)
data_line :: proc(ctx: ^Build_Context($M), columns: []Table_Column(M), item: Table_Row, index: int) -> Widget(M) {
	cells := make([]Widget(M), len(columns), ctx.allocator)
	for col, i in columns {
		value := item.cells[i] if i < len(item.cells) else ""
		cells[i] = expanded(padding(ctx, ctx.theme.space.xs, text(ctx, value)), weight = max(1, col.weight))
	}
	line := sized(row(ctx, cells), core.grow(), core.fixed(32))
	line.key = item.key
	line.background = ctx.theme.colors.surface if index % 2 == 0 else ctx.theme.colors.canvas
	return line
}

@(private)
Grid :: struct($M: typeid) { columns: []Table_Column(M), rows: []Table_Row }

// Column definitions and row storage are borrowed until layout finishes.
virtual_table :: proc(ctx: ^Build_Context($M), columns: []Table_Column(M), rows: []Table_Row, key: core.ID = 0) -> Widget(M) {
	grid := new(Grid(M),ctx.allocator)
	grid^ = {columns,rows}
	head := table(ctx, columns, nil)
	body := virtual_list(ctx,len(rows),32,proc(ctx: ^Build_Context(M), i: int, data: rawptr) -> Widget(M) {
		g := cast(^Grid(M))data
		return data_line(ctx,g.columns,g.rows[i],i)
	},grid,key)
	return column(ctx,{head,expanded(body)},align = .Stretch)
}

// Keep a flat index of expanded rows in the model. Collapsed descendants
// are absent, so scrolling doesn't need to traverse the tree.
Tree_Row :: struct($M: typeid) {
	label: string,
	depth: int,
	key: core.ID,
	activate: M,
	branch, expanded, selected, disabled: bool,
}

virtual_tree :: proc(ctx: ^Build_Context($M), rows: []Tree_Row(M), key: core.ID = 0) -> Widget(M) {
	index := new([]Tree_Row(M),ctx.allocator)
	index^ = rows
	return virtual_list(ctx,len(rows),32,proc(ctx: ^Build_Context(M), i: int, data: rawptr) -> Widget(M) {
		entry := (cast(^[]Tree_Row(M))data)^[i]
		prefix := "  "
		if entry.branch { prefix = "- " if entry.expanded else "+ " }
		label := fmt.aprintf("%s%s",prefix,entry.label,allocator=ctx.allocator)
		child := button(ctx,label,entry.activate,entry.key,.Ghost,entry.selected,entry.disabled)
		line := row(ctx,{expanded(child)})
		line.key = entry.key
		line.box.padding.left = min(ctx.viewport.w/2,f32(max(0,entry.depth))*16)
		return line
	},index,key)
}

// Heights and data must live through layout. Bump revision whenever the
// builder's data changes. Stable explicit widget keys preserve field state.
indexed_list :: proc(ctx: ^Build_Context($M), heights: ^core.Sum_Tree, revision: u64,
	build: proc(^Build_Context(M), int, rawptr) -> Widget(M), data: rawptr = nil, key: core.ID = 0) -> Widget(M) {
	count := len(heights.sums)
	node := virtual_list(ctx, count, 1, build, data, key)
	node.children[0].box.height = core.fixed(f32(core.sum_prefix(heights,count)))
	node.heights, node.revision = heights, revision
	return node
}

@(private)
Row_Source :: struct($M:typeid) { list: ^Widget(M), index: int }

@(private)
build_row :: proc($M:typeid) -> proc(Row_Source(M), ^Build_Context(M)) -> Widget(M) {
	return proc(source: Row_Source(M), c: ^Build_Context(M)) -> Widget(M) {
		return source.list.item(c, source.index, source.list.item_data)
	}
}
