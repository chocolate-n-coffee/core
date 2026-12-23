package application

import "core:strings"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
word_byte :: proc(ch: byte) -> bool {
	return ch >= 'a' && ch <= 'z' || ch >= 'A' && ch <= 'Z' || ch == '_' || ch >= '0' && ch <= '9' || ch >= 128
}

// Scan one visible line at a time. Offsets always refer to the original UTF-8.
@(private)
paint_code_line :: proc(c: ^Canvas, line: string, x,y,size: f32, p: theme.Palette) {
	cursor := x
	for i := 0; i < len(line); {
		start := i
		ch := line[i]
		i += 1
		color := p.ink
		if ch == '/' && i<len(line) && line[i]=='/' {
			i,color = len(line),p.muted
		} else if ch == '"' || ch == '\'' || ch == '`' {
			color = p.success
			for i<len(line) {
				b := line[i]
				i += 1
				if b == ch { break }
				if b == '\\' && i<len(line) { i += 1 }
			}
		} else if word_byte(ch) {
			for i<len(line) && word_byte(line[i]) { i += 1 }
			if ch >= '0' && ch <= '9' { color = p.warning }
			switch line[start:i] {
			case "proc","struct","enum","if","else","return","for","in","import","package","true","false","nil","defer","switch","case","when","func","fn","let","const","var": color = p.accent
			}
		}
		if ch != ' ' && ch != '\t' { c->text(line[start:i],cursor,y,size,color) }
		cursor += c->text_width(line[start:i],size)
	}
}

code_editor :: proc(ctx: ^Build_Context($M), value: string, change: proc(string) -> M, key: core.ID = 0,
	height: f32 = 200) -> Widget(M) {
	node := textarea(ctx,value,change,key=key)
	node.code = true
	return sized(node,core.grow(),core.fixed(height))
}

code_block :: proc(ctx: ^Build_Context($M), source: string, language := "Odin") -> Widget(M) {
	data := new(string,ctx.allocator)
	data^ = strings.clone(source,ctx.allocator)
	block := custom_canvas(ctx,proc(c: ^Canvas,r: core.Rect,t: ^theme.Theme,user: rawptr) {
		lines := (cast(^string)user)^
		y := r.y
		for line in strings.split_iterator(&lines,"\n") {
			paint_code_line(c,line,r.x,y,t.text.body,t.colors)
			y += c->line_height(t.text.body)
			if y >= r.y+r.h { break }
		}
	},data)
	block.label = data^
	block.box.height = core.fixed(f32(1+strings.count(source,"\n"))*ctx.theme.text.body*1.6)
	return surface(column(ctx,{typography(ctx,language,.Caption),block},ctx.theme.space.sm,core.inset(ctx.theme.space.md),.Stretch),ctx.theme.colors.sidebar)
}

// Source stays editable as plain UTF-8. Heading, list, quote and code blocks
// are composed from normal widgets and inherit the surrounding theme.
rich_text :: proc(ctx: ^Build_Context($M), source: string) -> Widget(M) {
	lines := source
	items := make([dynamic]Widget(M),ctx.allocator)
	for line in strings.split_iterator(&lines,"\n") {
		switch {
		case strings.has_prefix(line,"# "): append(&items,typography(ctx,line[2:],.Title))
		case strings.has_prefix(line,"## "): append(&items,typography(ctx,line[3:],.Heading))
		case strings.has_prefix(line,"> "): append(&items,surface(padding(ctx,8,typography(ctx,line[2:],.Muted)),ctx.theme.colors.hover))
		case strings.has_prefix(line,"- "): append(&items,row(ctx,{text(ctx,"•"),sized(text(ctx,line[2:],wrap=true),core.grow())},ctx.theme.space.sm))
		case strings.has_prefix(line,"    "): append(&items,code_block(ctx,line[4:]))
		case: append(&items,text(ctx,line,wrap=true))
		}
	}
	return column(ctx,items[:],ctx.theme.space.sm,align=.Stretch)
}

rich_text_editor :: proc(ctx: ^Build_Context($M), value: string, change: proc(string) -> M, key: core.ID = 0, height: f32 = 220) -> Widget(M) {
	edit := textarea(ctx,value,change,key=key)
	preview := scroll_view(ctx,rich_text(ctx,value))
	return sized(row(ctx,{expanded(edit),expanded(preview)},ctx.theme.space.md,.Stretch),core.grow(),core.fixed(height))
}
