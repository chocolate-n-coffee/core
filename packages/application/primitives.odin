package application

import "core:math"
import "core:strings"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Text_Style :: enum { Body, Caption, Heading, Title, Muted, Error }
typography :: proc(ctx: ^Build_Context($M), value: string, style: Text_Style = .Body) -> Widget(M) {
	t := ctx.theme.text
	color := ctx.theme.colors.ink
	size := t.body
	switch style {
	case .Body:
	case .Caption: size = t.caption
	case .Heading: size = t.heading
	case .Title: size = t.title
	case .Muted: color = ctx.theme.colors.muted
	case .Error: color = ctx.theme.colors.danger
	}
	return text(ctx, value, size, wrap = true, color = color)
}

label :: proc(ctx: ^Build_Context($M), value: string, required := false) -> Widget(M) {
	if required { return row(ctx, {text(ctx, value), typography(ctx, "*", .Error)}, ctx.theme.space.xs) }
	return text(ctx, value)
}

kbd :: proc(ctx: ^Build_Context($M), value: string) -> Widget(M) {
	return surface(padding(ctx, ctx.theme.space.xs, text(ctx, value, ctx.theme.text.caption)), ctx.theme.colors.hover)
}

aspect_ratio :: proc(ctx: ^Build_Context($M), ratio: f32, child: Widget(M)) -> Widget(M) {
	node := stack(ctx, {child})
	node.box.width, node.box.aspect, node.box.clip = core.grow(), ratio if ratio > 0 else 1, true
	return node
}

Direction :: enum { LTR, RTL }
// Reverse visual order without modifying the caller's children or UTF-8.
direction :: proc(ctx: ^Build_Context($M), children: []Widget(M), flow: Direction, gap: f32 = 0) -> Widget(M) {
	node := row(ctx, children, gap)
	if flow == .RTL {
		for i in 0..<len(children) { node.children[i] = children[len(children)-1-i] }
		node.box.justify = .End
	}
	return node
}

Icon :: enum { Add, Remove, Close, Check, Menu, Search, Back, Next, Up, Down, Play, Pause, File, Folder, Settings, Spinner }
@(private)
Symbol :: struct { glyph: Icon, phase: int, ink: Maybe(theme.Color) }

// Rasterize along the dominant axis so software and GPU canvases cover every pixel.
@(private)
stroke :: proc(c: ^Canvas, x,y,x2,y2,width: f32, color: theme.Color) {
	dx, dy := x2-x, y2-y
	horizontal := abs(dx) >= abs(dy)
	span := max(abs(dx),abs(dy))
	if span < 1 {
		c->fill({x-width/2,y-width/2,width,width},color)
		return
	}
	length := math.sqrt(dx*dx+dy*dy)
	thickness := max(1,math.round(width*length/span))
	steps := int(math.ceil(span))
	for i in 0..=steps {
		t := f32(i)/f32(steps)
		px, py := x+dx*t, y+dy*t
		if horizontal {
			c->fill({math.floor(px),math.round(py-thickness/2),1,thickness},color)
		} else {
			c->fill({math.round(px-thickness/2),math.floor(py),thickness,1},color)
		}
	}
}

@(private)
paint_symbol :: proc(c: ^Canvas, r: core.Rect, t: ^theme.Theme, data: rawptr) {
	s := cast(^Symbol)data
	ink := s.ink.? or_else t.colors.ink
	u := min(r.w,r.h)/24
	if u <= 0 { return }
	x,y,w := r.x+r.w/2,r.y+r.h/2,max(1.5,2*u)
	line :: proc(c: ^Canvas,x,y,u,w: f32,ink: theme.Color, a,b,d,e: f32) {
		stroke(c,x+a*u,y+b*u,x+d*u,y+e*u,w,ink)
	}
	switch s.glyph {
	case .Add, .Remove, .Menu:
		line(c,x,y,u,w,ink,-8,0,8,0)
		if s.glyph == .Add { line(c,x,y,u,w,ink,0,-8,0,8) }
		if s.glyph == .Menu { for dy in ([2]f32{-6,6}) { line(c,x,y,u,w,ink,-8,dy,8,dy) } }
	case .Close:
		line(c,x,y,u,w,ink,-7,-7,7,7)
		line(c,x,y,u,w,ink,-7,7,7,-7)
	case .Check:
		line(c,x,y,u,w,ink,-8,0,-3,5)
		line(c,x,y,u,w,ink,-3,5,8,-6)
	case .Back, .Next, .Play:
		sign: f32 = -1 if s.glyph == .Back else 1
		for dy in ([2]f32{-7,7}) { line(c,x,y,u,w,ink,-4*sign,dy,5*sign,0) }
		if s.glyph == .Play { line(c,x,y,u,w,ink,-4,-7,-4,7) }
	case .Up, .Down:
		sign: f32 = -1 if s.glyph == .Up else 1
		for dx in ([2]f32{-7,7}) { line(c,x,y,u,w,ink,dx,-4*sign,0,5*sign) }
	case .Pause:
		for dx in ([2]f32{-4,4}) { line(c,x,y,u,w,ink,dx,-7,dx,7) }
	case .File, .Folder:
		c->stroke_rect({x-8*u,y-6*u,16*u,13*u},w,ink)
		if s.glyph == .Folder { line(c,x,y,u,w,ink,-8,-8,-2,-8) }
		else { line(c,x,y,u,w,ink,-4,-1,4,-1) }
	case .Search, .Settings, .Spinner:
		for i in 0..<12 {
			a := f32(i)*math.PI/6
			dx,dy := math.cos(a),math.sin(a)
			if s.glyph == .Spinner {
				col := ink
				col.a = u8(int(ink.a)*(1+(i+12-s.phase)%12)/12)
				line(c,x,y,u,w,col,dx*7,dy*7,dx*10,dy*10)
			} else {
				offset: f32 = -2 if s.glyph == .Search else 0
				line(c,x,y,u,w,ink,offset+dx*6,offset+dy*6,offset+6*math.cos(a+math.PI/6),offset+6*math.sin(a+math.PI/6))
				if s.glyph == .Settings && i%2 == 0 { line(c,x,y,u,w,ink,dx*6,dy*6,dx*9,dy*9) }
			}
		}
		if s.glyph == .Search { line(c,x,y,u,w,ink,3,3,9,9) }
	}
}

icon :: proc(ctx: ^Build_Context($M), glyph: Icon, size: f32 = 0, color: Maybe(theme.Color) = nil) -> Widget(M) {
	size := size if size > 0 else (ctx.theme.components.icon if ctx.theme.components.icon>0 else theme.DEFAULT_COMPONENTS.icon)
	data := new(Symbol, ctx.allocator)
	data^ = {glyph, 0 if ctx.clock.reduced_motion else int(ctx.clock.now_ms/80%12), color}
	return sized(custom_canvas(ctx, paint_symbol, data),core.fixed(size),core.fixed(size))
}

spinner :: proc(ctx: ^Build_Context($M), size: f32 = 0) -> Widget(M) {
	return icon(ctx,.Spinner,size,ctx.theme.colors.accent)
}

avatar :: proc(ctx: ^Build_Context($M), initials: string, size: f32 = 0) -> Widget(M) {
	size := size if size > 0 else (ctx.theme.components.avatar if ctx.theme.components.avatar>0 else theme.DEFAULT_COMPONENTS.avatar)
	data := new(string,ctx.allocator)
	data^ = strings.clone(initials,ctx.allocator)
	node := custom_canvas(ctx, proc(c: ^Canvas,r: core.Rect,t: ^theme.Theme,p: rawptr) {
		s := (cast(^string)p)^
		font := min(r.w,r.h)*0.4
		c->fill_rounded(r,r.h/2,t.colors.accent)
		c->text(s,r.x+max(0,(r.w-c->text_width(s,font))/2),r.y+(r.h-c->line_height(font))/2,font,t.colors.on_accent,r.w)
	},data)
	node.label = data^
	return sized(node,core.fixed(size),core.fixed(size))
}

button_group :: proc(ctx: ^Build_Context($M), actions: []Widget(M), vertical := false) -> Widget(M) {
	if vertical { return column(ctx,actions,1,align=.Stretch) }
	return row(ctx,actions,1)
}

toggle :: proc(ctx: ^Build_Context($M), title: string, active: bool, change: M, key: core.ID = 0, disabled := false) -> Widget(M) {
	return button(ctx,title,change,key,.Outline,active,disabled)
}

input_group :: proc(ctx: ^Build_Context($M), prefix, input, suffix: Widget(M)) -> Widget(M) {
	return row(ctx,{prefix,sized(input,core.grow(),input.box.height),suffix},ctx.theme.space.sm)
}

input_otp :: proc(ctx: ^Build_Context($M), value: string, change: proc(string) -> M, digits := 6, key: core.ID = 0) -> Widget(M) {
	limit := clamp(digits,1,32)
	node := text_field(ctx,otp_digits(value,limit,ctx.allocator),change,"Verification code",key)
	node.digit_limit = limit
	return node
}

@(private)
otp_digits :: proc(value: string, limit: int, allocator := context.temp_allocator) -> string {
	buffer: [32]byte
	n := 0
	for ch in transmute([]byte)value {
		if n >= min(limit,len(buffer)) { break }
		if ch >= '0' && ch <= '9' { buffer[n] = ch; n += 1 }
	}
	return strings.clone(string(buffer[:n]),allocator)
}

item :: proc(ctx: ^Build_Context($M), title, description: string, leading, trailing: Widget(M)) -> Widget(M) {
	body := column(ctx,{text(ctx,title),typography(ctx,description,.Muted)},ctx.theme.space.xs)
	return row(ctx,{leading,sized(body,core.grow()),trailing},ctx.theme.space.md)
}

empty_state :: proc(ctx: ^Build_Context($M), title, description: string, action: Widget(M)) -> Widget(M) {
	return column(ctx,{typography(ctx,title,.Heading),typography(ctx,description,.Muted),action},
		ctx.theme.space.sm,core.inset(ctx.theme.space.lg),.Center)
}

// Row-major square RGBA sources. A mask uses the source alpha only.
Icon_Asset :: struct {
	side: int,
	pixels, retina: []theme.Color,
	mask: bool,
}
Glyph :: union { Icon, ^Icon_Asset }
Control_Icons :: struct {
	leading, trailing: Glyph,
	size, gap: f32,
	icon_only: bool,
}

has_icons :: proc(i: Control_Icons) -> bool {
	return i.leading != nil || i.trailing != nil
}

icon_content_width :: proc(i: Control_Icons, label: f32) -> f32 {
	count := int(i.leading != nil) + int(i.trailing != nil)
	size := i.size if i.size > 0 else 16
	if i.icon_only { return size }
	return label + f32(count)*(size+i.gap)
}

// Integrate the source area under one device pixel. Transparent pixels outside
// the asset contribute zero, including at fractional icon origins.
@(private)
asset_sample :: proc(pixels: []theme.Color, n: int, x,y,width,height: f64, mask: bool, ink: theme.Color) -> theme.Color {
	// Scale both grids by n so integer device bounds stay exact at half-alpha ties.
	side := f64(n)
	red, green, blue, alpha: f64
	for sy in max(0,int(math.floor(y/height)))..<min(n,int(math.ceil((y+side)/height))) {
		h := min(y+side,f64(sy+1)*height)-max(y,f64(sy)*height)
		for sx in max(0,int(math.floor(x/width)))..<min(n,int(math.ceil((x+side)/width))) {
			w := min(x+side,f64(sx+1)*width)-max(x,f64(sx)*width)
			p := pixels[sy*n+sx]
			a := w*h*f64(p.a)
			alpha += a
			if !mask {
				red += a*f64(p.r)
				green += a*f64(p.g)
				blue += a*f64(p.b)
			}
		}
	}
	if alpha <= 0 { return {} }
	coverage := alpha/(side*side)
	if mask { return {ink.r,ink.g,ink.b,u8(math.round(coverage*f64(ink.a)/255))} }
	return {u8(math.round(red/alpha)),u8(math.round(green/alpha)),u8(math.round(blue/alpha)),u8(math.round(coverage))}
}

@(private)
paint_filtered_asset :: proc(c: ^Canvas, r: core.Rect, pixels: []theme.Color, n: int, mask: bool, ink: theme.Color) {
	scale := max(1,c.scale)
	left, top := f64(r.x)*f64(scale), f64(r.y)*f64(scale)
	width, height := f64(r.w)*f64(scale), f64(r.h)*f64(scale)
	side := f64(n)
	first, end := int(math.floor(left)), int(math.ceil(left+width))
	for y in int(math.floor(top))..<int(math.ceil(top+height)) {
		start := first
		run: theme.Color
		for x in first..=end {
			color: theme.Color
			if x < end {
				color = asset_sample(pixels,n,(f64(x)-left)*side,(f64(y)-top)*side,width,height,mask,ink)
			}
			if color == run { continue }
			if run.a != 0 {
				c->fill({f32(start)/scale,f32(y)/scale,f32(x-start)/scale,1/scale},run)
			}
			start, run = x, color
		}
	}
}

@(private)
paint_glyph :: proc(c: ^Canvas, r: core.Rect, t: ^theme.Theme, glyph: Glyph, ink: theme.Color) {
	switch g in glyph {
	case Icon:
		symbol := Symbol{glyph=g, ink=ink}
		paint_symbol(c,r,t,&symbol)
	case ^Icon_Asset:
		if g == nil || g.side <= 0 { return }
		n, pixels := g.side, g.pixels
		if c.scale > 1 && len(g.retina) > 0 { n, pixels = n*2, g.retina }
		if len(pixels) != n*n || r.w <= 0 || r.h <= 0 { return }
		if min(r.w,r.h) < f32(g.side) || min(r.w,r.h)*max(1,c.scale) < f32(n) {
			paint_filtered_asset(c,r,pixels,n,g.mask,ink)
			return
		}
		for y in 0..<n {
			for x := 0; x < n; {
				color := pixels[y*n+x]
				end := x+1
				for end<n && pixels[y*n+end]==color { end+=1 }
				if color.a != 0 {
					if g.mask {
						color = {ink.r,ink.g,ink.b,u8((u32(ink.a)*u32(color.a)+127)/255)}
					}
					c->fill({r.x+r.w*f32(x)/f32(n),r.y+r.h*f32(y)/f32(n),
						r.w*f32(end-x)/f32(n),r.h/f32(n)},color)
				}
				x = end
			}
		}
	}
}

@(private)
Asset_Paint :: struct { asset: ^Icon_Asset, tint: Maybe(theme.Color) }

asset_icon :: proc(ctx: ^Build_Context($M), asset: ^Icon_Asset, size: f32, tint: Maybe(theme.Color) = nil) -> Widget(M) {
	data := new(Asset_Paint,ctx.allocator)
	data^ = {asset,tint}
	paint :: proc(c: ^Canvas,r: core.Rect,t: ^theme.Theme,user: rawptr) {
		a := cast(^Asset_Paint)user
		paint_glyph(c,r,t,a.asset,a.tint.? or_else t.colors.ink)
	}
	return sized(custom_canvas(ctx,paint,data),core.fixed(size),core.fixed(size))
}

@(private)
paint_control_icons :: proc(node: ^View_Node($M), ink: theme.Color) {
	w,r,c := node.widget,node.layout.bounds,node.canvas
	i,size := w.icons,font_size(node)
	side := min(r.h,r.w,i.size if i.size>0 else 16)
	y := r.y+(r.h-side)/2
	if i.icon_only {
		g := i.leading if i.leading != nil else i.trailing
		paint_glyph(c,{r.x+(r.w-side)/2,y,side,side},node.colors,g,ink)
		return
	}
	width := min(r.w, max(side, r.w-12),icon_content_width(i,c->text_width(w.label,size,w.face)))
	x := r.x+(r.w-width)/2
	if w.kind == .Menu_Item { x = r.x+min(6,(r.w-width)/2) }
	right := x+width
	if i.trailing != nil {
		paint_glyph(c,{right-side,y,side,side},node.colors,i.trailing,ink)
		right -= side+i.gap
	}
	if i.leading != nil && x+side <= right {
		paint_glyph(c,{x,y,side,side},node.colors,i.leading,ink)
		x += side+i.gap
	}
	if right>x {
		c->text(w.label,x,r.y+(r.h-c->line_height(size,w.face))/2,size,ink,right-x,w.face)
	}
}

@(private)
rounded_ancestor :: proc(n:^View_Node($M)) -> ^View_Node(M) {
	if n.portal_root { return nil }
	for a:=n.parent; a!=nil; a=a.parent {
		if style,ok:=a.widget.panel.?; ok && style.clip && style.radius>0 { return a }
		if a.portal_root { break }
	}
	return nil
}

@(private)
paint_shape :: proc(n:^View_Node($M), r:core.Rect, radius:f32, color:theme.Color, stroke:f32=0) {
	if r.w<=0 || r.h<=0 { return }
	if n.colors.corners==.Continuous && n.canvas.continuous_rect!=nil && radius>0 {
		n.canvas->continuous_rect(r,radius,stroke,color)
	} else if stroke>0 {
		n.canvas->stroke_rect(r,stroke,color)
	} else {
		n.canvas->fill_rounded(r,radius,color)
	}
}

@(private)
paint_panel :: proc(n:^View_Node($M), style:theme.Panel_Style) {
	c,r:=n.canvas,n.layout.bounds
	radius:=clamp(style.radius,0,min(r.w,r.h)/2)
	if style.elevation>0 && style.shadow.a>0 && rounded_ancestor(n)==nil {
		c->set_clip(n.layout.inherited_clip)
		shadow:=style.shadow
		shadow.a=max(1,shadow.a/4)
		for i in 1..=4 {
			d:=style.elevation*f32(i)/4
			paint_shape(n,{r.x-d,r.y-d+style.elevation/2,r.w+2*d,r.h+2*d},radius+d,shadow)
		}
		c->set_clip(n.layout.clip)
	}
	b:=clamp(style.border_width,0,min(r.w,r.h)/2) if style.border.a>0 else 0
	if b>0 && style.fill.a<255 && n.colors.corners==.Continuous && c.continuous_rect!=nil {
		paint_shape(n,r,radius,style.border,b)
	} else if b>0 { paint_shape(n,r,radius,style.border) }
	paint_shape(n,{r.x+b,r.y+b,r.w-2*b,r.h-2*b},max(0,radius-b),style.fill)
}

// The portable canvas exposes rectangular scissors. Split just the corner
// regions into disjoint device-pixel bands and paint the middle in one pass.
@(private)
paint_clipped :: proc(n:^View_Node($M), input:core.Interaction, clip:core.Rect, parent:^View_Node(M)) {
	if clip.w<=0 || clip.h<=0 { return }
	if parent==nil {
		saved:=n.layout.clip
		n.layout.clip=clip
		n.canvas->set_clip(clip)
		paint_node(n,input)
		if n.layout.scroll_limit>0 { n.canvas->set_clip(clip); paint_scrollbar(n) }
		n.layout.clip=saved
		return
	}
	r:=parent.layout.bounds
	radius:=min(parent.widget.panel.?.radius,min(r.w,r.h)/2)
	outer:=rounded_ancestor(parent)
	scale:=max(1,n.canvas.scale)
	y:=clip.y
	end:=clip.y+clip.h
	for y<end {
		next:=min(end,(math.floor(y*scale)+1)/scale)
		if y>=r.y+radius && y<r.y+r.h-radius { next=min(end,r.y+r.h-radius) }
		if next<=y { break }
		mid:=(y+next)/2
		dy:=max(0,r.y+radius-mid,mid-(r.y+r.h-radius))
		dx:=radius-math.sqrt(max(0,radius*radius-dy*dy))
		if parent.colors.corners==.Continuous && n.canvas.continuous_rect!=nil {
			dx=radius-math.sqrt(math.sqrt(max(0,radius*radius*radius*radius-dy*dy*dy*dy)))
		}
		band:=core.Rect{r.x+dx,y,max(0,r.w-2*dx),next-y}
		paint_clipped(n,input,core.intersect(clip,band),outer)
		y=next
	}
}
