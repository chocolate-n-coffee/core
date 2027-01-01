#+build !js
package application

import "core:mem"
import "core:testing"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

@(private)
test_context :: proc($M: typeid, arena: ^mem.Dynamic_Arena, canvas: ^Canvas,
	offsets: ^map[core.ID]Scroll_State, edits: ^map[core.ID]^Field_State, viewport: core.Rect) -> (Build_Context(M), Frame(M)) {
	allocator := mem.dynamic_arena_allocator(arena)
	return {allocator, viewport, theme.LIGHT, {}, nil}, {allocator = allocator, canvas = canvas, root_bounds = viewport,
		nodes = make([dynamic]^View_Node(M), allocator), controls = make([dynamic]core.Control, allocator),
		by_id = make(map[core.ID]^View_Node(M), allocator), scroll = offsets, edits = edits}
}

@(test)
keyed_widget_keeps_identity_when_siblings_move :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	var_scroll: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(var_scroll)
	defer destroy_fields(&edits)
	viewport := core.Rect{0, 0, 360, 120}
	ctx, frame := test_context(int, &arena, &canvas, &var_scroll, &edits, viewport)
	a := button(&ctx, "A", 1, key = 101)
	b := button(&ctx, "B", 2, key = 102)
	build_frame(&frame, &ctx, column(&ctx, {a, b}), {})
	wanted := frame.controls[1].id
	ctx, frame = test_context(int, &arena, &canvas, &var_scroll, &edits, viewport)
	build_frame(&frame, &ctx, column(&ctx, {b, a}), {})
	testing.expect_value(t, frame.controls[0].id, wanted)
	testing.expect_value(t, core.hit(frame.controls[:], 5, 5).id, wanted)
}

@(test)
modal_portal_routes_focus_and_input_to_the_panel :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	offsets: map[core.ID]Scroll_State
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	ctx, frame := test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 640, 480})
	open := button(&ctx, "Open", 1)
	close := button(&ctx, "Close", 2)
	content := column(&ctx, {open, dialog(&ctx, open, card(&ctx, {close}), true, 2)})
	build_frame(&frame, &ctx, content, {})
	testing.expect(t, frame.modal)
	testing.expect_value(t, len(frame.controls), 1)
	testing.expect_value(t, frame.controls[0].label, "Close")
	testing.expect_value(t, core.hit(frame.controls[:], 5, 5).id, 0)
}

@(test)
virtual_list_materializes_only_rows_in_the_viewport :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	offsets := make(map[core.ID]Scroll_State)
	edits: map[core.ID]^Field_State
	defer delete(offsets)
	defer destroy_fields(&edits)
	ctx, frame := test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 280, 100})
	widget := virtual_list(&ctx, 100_000, 20, proc(ctx: ^Build_Context(int), index: int, _: rawptr) -> Widget(int) {
		return button(ctx, "Row", index, key = core.ID(index + 1))
	}, key = 4)
	build_frame(&frame, &ctx, widget, {})
	testing.expect_value(t, len(frame.controls), 5)
	root := frame.nodes[0]
	testing.expect_value(t, root.layout.scroll_limit, 1_999_900)
	offsets[root.id] = {1040, 1}
	ctx, frame = test_context(int, &arena, &canvas, &offsets, &edits, {0, 0, 280, 100})
	build_frame(&frame, &ctx, widget, {})
	testing.expect_value(t, len(frame.controls), 5)
	first := frame.by_id[frame.controls[0].id]
	testing.expect_value(t, first.widget.on_press.? or_else -1, 52)
}

@(test)
calendar_uses_leap_year_and_sunday_start :: proc(t: ^testing.T) {
	testing.expect_value(t, calendar_weekday({2024, 2, 29}), 4)
	testing.expect_value(t, calendar_weekday({2026, 12, 6}), 0)
	testing.expect_value(t, calendar_adjacent({2026, 12, 7}, 1), Date{2027, 1, 1})
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	ctx := Build_Context(Date){allocator = mem.dynamic_arena_allocator(&arena), theme = theme.LIGHT}
	view := calendar(&ctx, {2024, 2, 1}, {2024, 2, 29}, proc(day: Date) -> Date { return day },
		proc(month: Date) -> Date { return month })
	count := 0
	for line in view.children[2:] {
		for entry in line.children {
			if entry.kind == .Button { count += 1 }
		}
	}
	testing.expect_value(t, count, 29)
}

@(private)
test_canvas :: proc() -> Canvas {
	return {
		text_width = proc(_: ^Canvas, value: string, size: f32, _: core.Typeface) -> f32 { return f32(len(value)) * size / 2 },
		line_height = proc(_: ^Canvas, size: f32, _: core.Typeface) -> f32 { return size },
	}
}

@(test)
control_ink_matches_presenter :: proc(t: ^testing.T) {
	c := test_canvas()
	c.fill = proc(_: ^Canvas, _: core.Rect, _: theme.Color) {}
	c.fill_rounded = proc(_: ^Canvas, _: core.Rect, _: f32, _: theme.Color) {}
	c.stroke_rect = c.fill_rounded
	c.text = proc(c: ^Canvas, _: string, _,_,_: f32, color: theme.Color, _: f32, _: core.Typeface) {
		(cast(^theme.Color)c.user)^ = color
	}
	tokens := theme.LIGHT
	ink: theme.Color
	c.user = &ink
	presented: theme.Color
	context.user_ptr = &presented
	session: Session(int)
	defer delete(session.frame.nodes)
	node := View_Node(int){colors=&tokens,canvas=&c,interactive=true,id=22}
	node.layout.bounds = {0,0,110,30}
	append(&session.frame.nodes,&node)
	for kind in ([]Kind{.Button,.Menu_Item,.Tab}) {
		for disabled in ([]bool{false,true}) {
			node.widget = {kind=kind,label="Test",variant=.Ghost,selected=true,disabled=disabled,
				foreground=theme.Color{20,70,80,190}}
			for custom in ([]bool{true,false}) {
				if !custom { node.widget.foreground = nil }
				paint_node(&node,{})
				present_nodes(&session,proc(info: Surface_Node(int)) -> bool {
					(cast(^theme.Color)context.user_ptr)^ = info.look.ink
					return false
				})
				expected := theme.Color{20,70,80,190} if custom else (tokens.colors.muted if disabled else tokens.colors.ink)
				testing.expect_value(t,ink,expected)
				testing.expect_value(t,presented,ink)
			}
		}
	}
}

@(test)
composer_reflows_without_resetting_selection :: proc(t: ^testing.T) {
	session: Session(int)
	init_session(&session,{}, {},test_canvas(),{})
	defer destroy_session(&session)
	view :: proc(value:string, ctx:^Build_Context(int)) -> Widget(int) {
		field := styled(textarea(ctx,value,proc(_:string)->int{return 0},key=42,min_rows=1,max_rows=7),.Message)
		stack := column(ctx,{field})
		stack.box.justify = .End
		return stack
	}
	tokens := theme.LIGHT
	tokens.styles[.Message] = {size=12,line_height=18,face=.Mono}
	present :: proc(_: Surface_Node(int)) -> bool { return false }
	for value in ([]string{"a","中🙂\n\n\n\n\n\n","a\nb\nc\nd\ne\nf\ng\nh\n","x"}) {
		draw_session(&session,value,view,tokens,{0,0,150,200},present)
		n := session.frame.nodes[1]
		r := n.layout.bounds
		testing.expect_value(t,r.y+r.h,f32(200))
		testing.expect_value(t,r.h,f32(30 if len(value)==1 else 138))
		core.text_edit_set_selection(&n.edit.edit,len(value),len(value))
		caret := field_caret(n)
		testing.expect(t,caret.y+caret.h<=r.y+r.h)
	}
	long :: "abcdefghijklmnopqrstuvwxy"
	draw_session(&session,long,view,tokens,{0,0,180,200},present)
	field := session.frame.nodes[1].edit
	core.text_edit_set_selection(&field.edit,3,8)
	_ = core.text_edit_set_composition(&field.edit,"漢",0,1)
	draw_session(&session,long,view,tokens,{0,0,78,200},present)
	testing.expect_value(t,len(field.lines),3)
	testing.expect_value(t,field.edit.cursor,8)
	testing.expect_value(t,field.edit.anchor,3)
	testing.expect_value(t,core.text_edit_composition(&field.edit).text,"漢")
	tokens.styles[.Message].size = 20
	draw_session(&session,long,view,tokens,{0,0,78,200},present)
	testing.expect_value(t,len(field.lines),5)
}

@(test)
asset_scale_tint_and_fractional_bounds :: proc(t:^testing.T) {
	tokens := theme.LIGHT
	pixels := [1]theme.Color{{20,30,40,128}}
	retina := [4]theme.Color{{90,30,40,128},{90,30,40,128},{90,30,40,128},{90,30,40,128}}
	asset := Icon_Asset{1,pixels[:],retina[:],false}
	Record :: struct { bounds:core.Rect, color:theme.Color }
	record: Record
	c := Canvas{user=&record,fill=proc(c:^Canvas,r:core.Rect,color:theme.Color) {
		(cast(^Record)c.user)^ = {r,color}
	}}
	for scale in ([]f32{1,2}) {
		c.scale = scale
		asset.mask = false
		paint_glyph(&c,{0.5,0.5,14,14},&tokens,&asset,tokens.colors.ink)
		testing.expect_value(t,record.bounds.x,f32(0.5))
		testing.expect_value(t,record.bounds.w,f32(14))
		testing.expect_value(t,record.bounds.y+record.bounds.h,f32(14.5))
		testing.expect_value(t,record.color,pixels[0] if scale==1 else retina[0])
		asset.mask = true
		paint_glyph(&c,{0.5,0.5,20,20},&tokens,&asset,{9,8,7,128})
		testing.expect_value(t,record.color,theme.Color{9,8,7,64})
	}
}

@(test)
asset_downscale_preserves_arrow_coverage :: proc(t:^testing.T) {
	tokens := theme.LIGHT
	pixels: [16*16]theme.Color
	for row in ([]int{3,12}) {
		pixels[row*16+6].a = 22
		pixels[row*16+7].a = 84
	}
	for row in ([]int{7,8}) {
		for x in 4..<13 { pixels[row*16+x].a = 128 }
	}
	asset := Icon_Asset{side=16,pixels=pixels[:],mask=true}
	Record :: struct { alpha: [30][30]u8, aligned: bool }
	for scale in ([]f32{1,2}) {
		for shift in ([]f32{0,0.25,-0.25}) {
			record := Record{aligned=true}
			c := Canvas{scale=scale,user=&record,fill=proc(c:^Canvas,r:core.Rect,color:theme.Color) {
				out := cast(^Record)c.user
				x,y := (r.x-10)*c.scale,(r.y-31)*c.scale
				w := r.w*c.scale
				if x!=f32(int(x)) || y!=f32(int(y)) || w!=f32(int(w)) || r.h*c.scale!=1 {
					out.aligned = false
					return
				}
				for i in 0..<int(w) { out.alpha[int(y)+1][int(x)+1+i] = color.a }
			}}
			paint_glyph(&c,{10,31+shift/scale,14,14},&tokens,&asset,{9,8,7,255})
			testing.expect(t,record.aligned)
			total := 0
			for row,y in record.alpha {
				for a,x in row {
					total += int(a)
					if shift==0 && y<=int(14*scale)+1 {
						testing.expect_value(t,a,record.alpha[int(14*scale)+1-y][x])
					}
				}
			}
			expected := f32(2*(22+84+9*128))*0.875*0.875*scale*scale
			testing.expect(t,abs(f32(total)-expected)<0.01*expected)
			if scale==1 && shift==0 {
				testing.expect_value(t,record.alpha[3][7],u8(29))
				testing.expect_value(t,record.alpha[7][9],u8(112))
			}
		}
	}
}

@(test)
asset_downscale_filters_retina_in_premultiplied_color :: proc(t:^testing.T) {
	pixels: [4]theme.Color
	retina: [16]theme.Color
	retina[0] = {255,0,0,0}
	retina[1] = {0,0,255,128}
	asset := Icon_Asset{2,pixels[:],retina[:],false}
	tokens := theme.LIGHT
	result: theme.Color
	c := Canvas{scale=2,user=&result,fill=proc(c:^Canvas,r:core.Rect,color:theme.Color) {
		(cast(^theme.Color)c.user)^ = color
	}}
	paint_glyph(&c,{0,0,1,1},&tokens,&asset,tokens.colors.ink)
	testing.expect_value(t,result,theme.Color{0,0,255,32})
}

@(test)
editing_with_transparent_focus :: proc(t: ^testing.T) {
	Trace :: struct { hints: int, caret, selection, marked, visible: bool }
	trace: Trace
	context.user_ptr = &trace
	c := test_canvas()
	c.user = &trace
	c.set_clip = proc(_: ^Canvas, _: core.Rect) {}
	c.fill_rounded = proc(_: ^Canvas, _: core.Rect, _: f32, _: theme.Color) {}
	c.stroke_rect = c.fill_rounded
	c.fill = proc(c: ^Canvas, _: core.Rect, ink: theme.Color) {
		p := cast(^Trace)c.user
		p.caret ||= ink == theme.LIGHT.colors.focus
		p.selection ||= ink == theme.LIGHT.colors.selection
	}
	c.text = proc(c: ^Canvas, s: string, _,_,_: f32, _: theme.Color, _: f32, _: core.Typeface) {
		p := cast(^Trace)c.user
		if s == "Hint" { p.hints += 1 }
		p.marked ||= s == "字"
	}
	tokens := theme.LIGHT
	tokens.colors.hover = tokens.colors.surface
	tokens.painter = proc(t: ^theme.Theme, v: theme.Variant, state: theme.Visual) -> theme.Appearance {
		(cast(^Trace)context.user_ptr).visible = state.focus_visible
		return {fill=t.colors.surface}
	}
	field: Field_State
	defer core.text_edit_destroy(&field.edit)
	testing.expect(t, core.text_edit_init(&field.edit,"")==nil)
	node := View_Node(int){id=1, canvas=&c, colors=&tokens, edit=&field, widget={kind=.Text_Field, placeholder="Hint"}}
	node.layout.bounds = {0,0,180,36}
	node.layout.clip = node.layout.bounds
	paint_node(&node,{focused=1,focus_visible=true})
	testing.expect(t,trace.hints==1 && trace.caret && trace.visible)
	trace = {}
	testing.expect(t,insert_field(&node,"abc"))
	core.text_edit_set_selection(&field.edit,0,3)
	paint_node(&node,{focused=1,hovered=1})
	testing.expect(t,trace.hints==0 && trace.selection && trace.caret && !trace.visible)
	trace = {}
	testing.expect(t, core.text_edit_apply(&field.edit,.Backspace))
	paint_node(&node,{focused=1})
	testing.expect(t,trace.hints==1 && trace.caret)
	trace = {}
	_ = core.text_edit_set_composition(&field.edit,"字")
	paint_node(&node,{focused=1})
	testing.expect(t,trace.hints==0 && trace.marked && trace.caret)
	core.text_edit_clear_composition(&field.edit)
	trace = {}
	paint_node(&node,{focused=1})
	testing.expect(t,trace.hints==1 && trace.caret && !trace.marked)
	_ = core.text_edit_set_composition(&field.edit,"字")
	testing.expect(t,insert_field(&node,"字"))
	trace = {}
	paint_node(&node,{focused=1})
	testing.expect(t,trace.hints==0 && trace.marked && core.text_edit_composition(&field.edit).text=="")
}

@(test)
continuous_panel_and_menu_keep_geometry :: proc(t:^testing.T) {
	Record :: struct { bounds:core.Rect, radius, stroke:f32, color:theme.Color }
	c := test_canvas()
	record: Record
	c.user=&record
	c.fill_rounded=proc(c:^Canvas,r:core.Rect,radius:f32,color:theme.Color) {
		(cast(^Record)c.user)^={r,radius,0,color}
	}
	c.continuous_rect=proc(c:^Canvas,r:core.Rect,radius,stroke:f32,color:theme.Color) {
		(cast(^Record)c.user)^={r,radius,stroke,color}
	}
	c.text=proc(_:^Canvas,_:string,_,_,_:f32,_:theme.Color,_:f32,_:core.Typeface) {}
	tokens:=theme.DARK
	tokens.corners=.Continuous
	tokens.radius.md=8
	node:=View_Node(int){id=1,canvas=&c,colors=&tokens}
	bounds:=core.Rect{6,6,208,29}
	node.layout.bounds=bounds
	node.layout.clip=bounds
	node.widget={kind=.Menu_Item,variant=.Ghost}
	for selected in ([2]bool{true,false}) {
		node.widget.selected=selected
		paint_node(&node,{hovered=0 if selected else 1})
		testing.expect_value(t,record,Record{bounds,8,0,tokens.colors.hover})
	}
	node.widget.selected=false
	paint_node(&node,{focused=1,focus_visible=true})
	testing.expect_value(t,record,Record{bounds,8,2,tokens.colors.focus})
	testing.expect_value(t,node.layout.clip,bounds)
	testing.expect_value(t,node.layout.bounds,bounds)
	paint_panel(&node,{radius=999,fill=tokens.colors.sidebar})
	testing.expect_value(t,record,Record{bounds,14.5,0,tokens.colors.sidebar})
	tokens.corners=.Circular
	c.continuous_rect=nil
	paint_panel(&node,{radius=12,fill=tokens.colors.sidebar})
	testing.expect_value(t,record,Record{bounds,12,0,tokens.colors.sidebar})
}

@(test)
empty_editor_restores_placeholder_and_focus_after_dialog :: proc(t:^testing.T) {
	view :: proc(open:bool,c:^Build_Context(int))->Widget(int) {
		field:=text_field(c,"",proc(_:string)->int{return 0},"Search",key=10)
		return dialog(c,field,card(c,{button(c,"Done",1,key=11)}),open,0)
	}
	c:=test_canvas()
	hints:int
	c.user=&hints
	c.set_clip=proc(_: ^Canvas,_:core.Rect){}
	c.fill=proc(_: ^Canvas,_:core.Rect,_:theme.Color){}
	c.fill_rounded=proc(_: ^Canvas,_:core.Rect,_:f32,_:theme.Color){}
	c.stroke_rect=c.fill_rounded
	c.text=proc(c:^Canvas,text:string,_,_,_:f32,_:theme.Color,_:f32,_:core.Typeface) {
		if text=="Search" { (cast(^int)c.user)^+=1 }
	}
	s:Session(int)
	c.clear_clip=proc(_: ^Canvas){}
	init_session(&s,{}, {},c,{
		set_text_input=proc(_:^Services,_:bool)->bool{return true},
		set_text_area=proc(_:^Services,_:core.Rect)->bool{return true},
	})
	defer destroy_session(&s)
	r:=core.Rect{0,0,360,160}
	draw_session(&s,false,view,theme.LIGHT,r,no_paint)
	field:=s.frame.controls[0]
	for pointer in ([2]bool{false,true}) {
		if pointer {
			_ = input_session(&s,{kind=.Down,x=field.bounds.x+4,y=field.bounds.y+4})
			_ = input_session(&s,{kind=.Up,x=field.bounds.x+4,y=field.bounds.y+4})
		} else { _ = input_session(&s,{kind=.Key,key=.Tab}) }
		for restored in ([2]bool{false,true}) {
			if restored { draw_session(&s,true,view,theme.LIGHT,r,no_paint) }
			hints=0
			draw_session(&s,false,view,theme.LIGHT,r,proc(n:Surface_Node(int))->bool{return n.item.kind==.Text_Field})
			testing.expect_value(t,hints,1)
			testing.expect_value(t,s.navigation.scene.interaction.focused,field.id)
			testing.expect_value(t,s.navigation.scene.interaction.focus_visible,!pointer)
		}
	}
}
