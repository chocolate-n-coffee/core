package application

import "core:math"
import "core:slice"
import "core:strings"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Chart_Style :: enum { Bars, Line, Area }
@(private)
Plot :: struct { values: []f32, style: Chart_Style, progress: f32 }

chart :: proc(ctx: ^Build_Context($M), values: []f32, style: Chart_Style = .Bars, height: f32 = 140,
	progress: f32 = 1, description := "") -> Widget(M) {
	plot := new(Plot,ctx.allocator)
	plot^ = {make([]f32,len(values),ctx.allocator),style,clamp(progress,0,1)}
	for v,i in values {
		if !math.is_nan(v) && !math.is_inf(v,0) { plot.values[i] = v }
	}
	node := sized(custom_canvas(ctx,paint_chart,plot),core.grow(),core.fixed(height))
	node.label = strings.clone(description,ctx.allocator)
	return node
}

@(private)
paint_chart :: proc(c: ^Canvas,r: core.Rect,t: ^theme.Theme,data: rawptr) {
	plot := cast(^Plot)data
	n := len(plot.values)
	if n == 0 || r.w <= 0 || r.h <= 0 { return }
	lo,hi: f64
	for v in plot.values { lo,hi = min(lo,f64(v)),max(hi,f64(v)) }
	if lo == hi { hi = 1 }
	base := r.y+r.h*f32(hi/(hi-lo))
	c->fill({r.x,min(r.y+r.h-1,base),r.w,1},t.colors.border)
	step := r.w/f32(n)
	px,py: f32
	for v,i in plot.values {
		x := r.x+(f32(i)+0.5)*step
		y := base-r.h*f32(f64(v)/(hi-lo))*plot.progress
		if plot.style == .Bars {
			width := max(1,step-min(step*0.2,4))
			if y != base { c->fill_rounded({x-width/2,min(y,base),width,abs(y-base)},min(3,width/2),t.colors.accent) }
		} else {
			if i > 0 {
				if plot.style == .Area {
					col := t.colors.accent
					col.a = 48
					for j in 0..<int(math.ceil(step)) {
						h := py+(y-py)*f32(j)/step
						c->fill({px+f32(j),min(h,base),1,abs(base-h)},col)
					}
				}
				stroke(c,px,py,x,y,2,t.colors.accent)
			}
			if step > 8 { c->fill_rounded({x-3,y-3,6,6},3,t.colors.accent) }
		}
		px,py = x,y
	}
}

Table_Query :: struct {
	filter: string,
	sort_column: int,
	sort, descending: bool,
	page, page_size: int,
}

@(private)
Ranked_Row :: struct { row: Table_Row, value: string, index: int, descending: bool }

// Borrow original cells. Filtering and sorting use the build arena.
// For large remote datasets, pass already filtered pages to virtual_table instead.
query_rows :: proc(ctx: ^Build_Context($M), rows: []Table_Row, query: Table_Query) -> (page: []Table_Row,total: int) {
	if !query.sort && query.filter == "" {
		page = rows
	} else {
		matches := make([dynamic]Ranked_Row,0,len(rows),ctx.allocator)
		needle := strings.to_lower(query.filter,ctx.allocator)
		for r,i in rows {
			found := needle == ""
			if !found {
				for cell in r.cells {
					if strings.contains(strings.to_lower(cell,ctx.allocator),needle) { found = true; break }
				}
			}
			if !found { continue }
			value := r.cells[query.sort_column] if query.sort_column >= 0 && query.sort_column < len(r.cells) else ""
			append(&matches,Ranked_Row{r,value,i,query.descending})
		}
		if query.sort {
			slice.sort_by(matches[:],proc(a,b: Ranked_Row) -> bool {
				if a.value == b.value { return a.index < b.index }
				return a.value > b.value if a.descending else a.value < b.value
			})
		}
		page = make([]Table_Row,len(matches),ctx.allocator)
		for match,i in matches { page[i] = match.row }
	}
	total = len(page)
	if query.page_size > 0 && total > 0 {
		start := clamp(query.page,0,(total-1)/query.page_size)*query.page_size
		page = page[start:start+min(query.page_size,total-start)]
	}
	return
}

data_table :: proc(ctx: ^Build_Context($M), columns: []Table_Column(M), rows: []Table_Row, query: Table_Query,
	key: core.ID = 0) -> Widget(M) {
	page,_ := query_rows(ctx,rows,query)
	if len(page) == 0 { return column(ctx,{table(ctx,columns,nil),typography(ctx,"No matching rows",.Muted)},ctx.theme.space.md,align=.Stretch) }
	return virtual_table(ctx,columns,page,key)
}
