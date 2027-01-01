#+build !js
package application

import "core:testing"
import "core:mem"
import core "cnc:cnc_core"

@(test)
motion_obeys_clock_and_accessibility :: proc(t: ^testing.T) {
	testing.expect_value(t,transition({now_ms=5},10,100,2,8),f32(2))
	testing.expect_value(t,transition({now_ms=60},10,100,2,8),f32(5))
	testing.expect_value(t,transition({now_ms=110},10,100,2,8,.Spring),f32(8))
	testing.expect_value(t,transition({reduced_motion=true},10,100,2,8),f32(8))
	testing.expect_value(t,transition({},0,0,2,8),f32(8))
}

@(test)
shortcut_priority_and_repeat :: proc(t: ^testing.T) {
	commands := [?]Command(int){
		{keycode='k', modifiers={.Super}, message=1},
		{keycode='k', modifiers={.Super}, message=2, scope=5},
	}
	event := core.Native_Event{kind=.Key_Down,keycode='k',modifiers={.Super,.Caps_Lock}}
	testing.expect_value(t,shortcut(commands[:],event,5).? or_else 0,2)
	testing.expect_value(t,shortcut(commands[:],event,9).? or_else 0,1)
	event.repeat = true
	testing.expect(t,shortcut(commands[:],event,5)==nil)
}

@(test)
million_rows_keep_last_page_visible :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	session: Session(int)
	defer delete(session.scroll)
	ctx, frame := test_context(int,&arena,&canvas,&session.scroll,&session.edits,{0,0,320,160})
	list := virtual_list(&ctx,1_000_000,32,proc(ctx: ^Build_Context(int),i: int,_: rawptr)->Widget(int){
		return button(ctx,"Row",i)
	})
	build_frame(&frame,&ctx,list,{})
	session.frame = frame
	testing.expect(t,input_session(&session,{kind=.Key,key=.End}))
	ctx, frame = test_context(int,&arena,&canvas,&session.scroll,&session.edits,{0,0,320,160})
	build_frame(&frame,&ctx,list,{})
	session.frame = frame
	nodes := inspect(&session)
	testing.expect_value(t,len(frame.controls),5)
	last := nodes[len(nodes)-1]
	testing.expect(t,last.actionable && last.parent == nodes[0].id)
	testing.expect_value(t,frame.by_id[last.id].widget.on_press.? or_else -1,999_999)
	testing.expect_value(t,last.bounds.y,f32(128))
}

@(test)
virtual_data_limits_widgets_to_viewport :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	canvas := test_canvas()
	offsets: map[core.ID]Scroll_State
	defer delete(offsets)
	edits: map[core.ID]^Field_State
	ctx, frame := test_context(int,&arena,&canvas,&offsets,&edits,{0,0,400,128})
	rows: [100]Tree_Row(int)
	for &r,i in rows { r = {label="Branch",depth=i,activate=i} }
	build_frame(&frame,&ctx,virtual_tree(&ctx,rows[:]),{})
	testing.expect_value(t,len(frame.controls),4)
	ctx, frame = test_context(int,&arena,&canvas,&offsets,&edits,{0,0,400,164})
	cells: [100]Table_Row
	for &r in cells { r.cells = {"A","B"} }
	build_frame(&frame,&ctx,virtual_table(&ctx,{{title="Name"},{title="Value"}},cells[:]),{})
	count := 0
	for node in frame.nodes { if node.widget.label == "A" { count += 1 } }
	testing.expect_value(t,count,4)
}

@(test)
indexed_rows_recycle_storage_without_reusing_messages :: proc(t: ^testing.T) {
	tree := core.make_sum_tree(1_000_000,20)
	defer core.destroy_sum_tree(&tree)
	testing.expect(t,core.sum_set(&tree,0,40))
	testing.expect_value(t,core.sum_seek(&tree,39),0)
	testing.expect_value(t,core.sum_seek(&tree,40),1)
	testing.expect_value(t,core.sum_prefix(&tree,1_000_000),f64(20_000_020))
	session: Session(int)
	init_session(&session,{}, {},test_canvas(),{})
	defer destroy_session(&session)
	for step in 0..<5 {
		mem.dynamic_arena_reset(&session.arena)
		ctx,frame := test_context(int,&session.arena,&session.canvas,&session.scroll,&session.edits,{0,0,200,80})
		frame.rows,frame.sequence = &session.rows,u64(step+1)
		list := indexed_list(&ctx,&tree,0,proc(c: ^Build_Context(int),i:int,_:rawptr) -> Widget(int) {
			return button(c,"Row",i)
		})
		build_frame(&frame,&ctx,list,{})
		first := frame.controls[0]
		testing.expect_value(t,frame.by_id[first.id].widget.on_press.? or_else -1,step)
		testing.expect(t,len(frame.controls)<=4)
		if step>0 { testing.expect(t,session.rows.hits>=2) }
		if step>=2 { testing.expect_value(t,session.rows.recycled,1) }
		testing.expect(t,scroll_at(&frame,&session.scroll,{kind=.Wheel,x=3,y=3,wheel=first.bounds.h}))
		sweep_scene(&session.rows,recycle=true)
	}
}

@(test)
tiles_rebuild_only_on_entry_or_revision :: proc(t: ^testing.T) {
	session: Session(int)
	init_session(&session,{}, {},test_canvas(),{})
	defer destroy_session(&session)
	State :: struct { builds: int, revision: int }
	s: State
	for step in 0..<4 {
		mem.dynamic_arena_reset(&session.arena)
		ctx,frame := test_context(int,&session.arena,&session.canvas,&session.scroll,&session.edits,{0,0,200,80})
		frame.rows,frame.sequence = &session.rows,u64(step+1)
		if step == 2 { s.revision = 100 }
		list := tiled_list(&ctx,11,20,proc(c: ^Build_Context(int),i:int,data:rawptr) -> Widget(int) {
			state := cast(^State)data
			state.builds += 1
			return button(c,"Row",i+state.revision)
		},proc(first,count:int,data:rawptr) -> u64 {
			return u64((cast(^State)data).revision)
		},&s)
		build_frame(&frame,&ctx,list,{})
		testing.expect_value(t,len(frame.controls),4)
		first := frame.controls[0]
		testing.expect_value(t,frame.by_id[first.id].widget.on_press.? or_else -1,step+s.revision if step < 3 else 107)
		expected := [4]int{8,8,16,19}
		testing.expect_value(t,s.builds,expected[step])
		if step < 3 { testing.expect(t,scroll_at(&frame,&session.scroll,{kind=.Wheel,x=3,y=3,wheel=100 if step==2 else 20})) }
		sweep_scene(&session.rows,recycle=true)
	}
}

@(test)
tiled_layout_invalidates_per_group_and_scale :: proc(t: ^testing.T) {
	session: Session(int)
	init_session(&session,{}, {},test_canvas(),{})
	defer destroy_session(&session)
	revision: int
	for step in 0..<5 {
		mem.dynamic_arena_reset(&session.arena)
		if step == 2 { revision = 32 }
		if step == 3 { session.canvas.scale = 2 }
		ctx,frame := test_context(int,&session.arena,&session.canvas,&session.scroll,&session.edits,{0,0,200,320})
		frame.rows, frame.sequence = &session.rows,u64(step+1)
		list := tiled_list(&ctx,1_000_000,20,proc(c: ^Build_Context(int),i:int,data:rawptr) -> Widget(int) {
			value := i
			if i==10 { value += (cast(^int)data)^ }
			return button(c,"Row",value)
		},proc(first,count:int,data:rawptr) -> u64 {
			return u64((cast(^int)data)^) if first<=10 && first+count>10 else 0
		},&revision,key=17)
		build_frame(&frame,&ctx,list,{})
		expected := [5]int{0,16,8,0,16}
		testing.expect_value(t,frame.layout_reused,expected[step])
		testing.expect_value(t,len(frame.controls),16)
		for control,i in frame.controls {
			row := frame.by_id[control.id]
			testing.expect_value(t,row.widget.on_press.? or_else -1,i+revision if i==10 else i)
			testing.expect_value(t,control.bounds.y,f32(i*20))
		}
		sweep_scene(&session.rows,recycle=true)
	}
}
