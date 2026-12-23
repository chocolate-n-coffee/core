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
