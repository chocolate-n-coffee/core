package application

import "core:fmt"
import core "cnc:cnc_core"

toolbar :: proc(ctx: ^Build_Context($M), actions: []Widget(M)) -> Widget(M) {
	return surface(padding(ctx,ctx.theme.space.sm,row(ctx,actions,ctx.theme.space.sm)),ctx.theme.colors.surface)
}

titlebar :: proc(ctx: ^Build_Context($M), title: string, actions: []Widget(M)) -> Widget(M) {
	return toolbar(ctx,{sized(text(ctx,title),core.grow()),button_group(ctx,actions)})
}

status_bar :: proc(ctx: ^Build_Context($M), status, detail: string) -> Widget(M) {
	return toolbar(ctx,{sized(typography(ctx,status,.Caption),core.grow()),typography(ctx,detail,.Caption)})
}

navigation_menu :: proc(ctx: ^Build_Context($M), entries: []Choice(M), vertical := false) -> Widget(M) {
	items := make([]Widget(M),len(entries),ctx.allocator)
	for entry,i in entries {
		items[i] = button(ctx,entry.label,entry.message,entry.key,.Ghost,entry.selected,entry.disabled)
		if vertical { items[i].kind = .Menu_Item }
	}
	if vertical { return column(ctx,items,ctx.theme.space.xs,align=.Stretch) }
	return row(ctx,items,ctx.theme.space.xs)
}

sidebar :: proc(ctx: ^Build_Context($M), title: string, entries: []Choice(M), key: core.ID = 0) -> Widget(M) {
	content := column(ctx,{typography(ctx,title,.Caption),scroll_view(ctx,navigation_menu(ctx,entries,true),key)},
		ctx.theme.space.sm,core.inset(ctx.theme.space.md),.Stretch)
	return surface(content,ctx.theme.colors.sidebar)
}

Menu_Group :: struct($M: typeid) { title: string, show: M, choices: []Choice(M) }
menubar :: proc(ctx: ^Build_Context($M), groups: []Menu_Group(M), active: int, dismiss: M) -> Widget(M) {
	items := make([]Widget(M),len(groups),ctx.allocator)
	for g,i in groups {
		trigger := button(ctx,g.title,g.show,variant=.Ghost,selected=i==active)
		items[i] = dropdown_menu(ctx,trigger,g.choices,i==active,dismiss)
	}
	return toolbar(ctx,items)
}

sheet :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M), open: bool, dismiss: M, left := false) -> Widget(M) {
	return overlay(ctx,trigger,content,.Left if left else .Right,open,true,dismiss)
}

drawer :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M), open: bool, dismiss: M) -> Widget(M) {
	return overlay(ctx,trigger,content,.Bottom,open,true,dismiss)
}

// Use an actionable trigger so that the keyboard can reveal the same details.
hover_card :: proc(ctx: ^Build_Context($M), trigger, content: Widget(M)) -> Widget(M) {
	return overlay(ctx,trigger,content,.Hover,true)
}

carousel :: proc(ctx: ^Build_Context($M), slides: []Widget(M), index: int, previous, next: M) -> Widget(M) {
	if len(slides) == 0 { return {} }
	i := clamp(index,0,len(slides)-1)
	count := fmt.aprintf("%d / %d",i+1,len(slides),allocator=ctx.allocator)
	return column(ctx,{slides[i],pagination(ctx,count,previous,next,i>0,i+1<len(slides))},ctx.theme.space.sm,align=.Stretch)
}

Property :: struct($M:typeid) { name: string, editor: Widget(M) }
property_grid :: proc(ctx: ^Build_Context($M), properties: []Property(M), width: f32 = 0) -> Widget(M) {
	width := width if width > 0 else ctx.theme.components.property_label
	rows := make([]Widget(M),len(properties),ctx.allocator)
	for prop,i in properties {
		rows[i] = row(ctx,{sized(label(ctx,prop.name),core.fixed(width)),sized(prop.editor,core.grow(),prop.editor.box.height)},ctx.theme.space.sm)
	}
	return column(ctx,rows,ctx.theme.space.sm,align=.Stretch)
}

inspector :: proc(ctx: ^Build_Context($M), title: string, children: []Widget(M)) -> Widget(M) {
	panel := card(ctx,{typography(ctx,title,.Heading),separator(ctx),column(ctx,children,ctx.theme.space.sm,align=.Stretch)})
	panel.box.align = .Stretch
	return panel
}

// Use the same content in Application.panel.view for the detached window.
dock_panel :: proc(ctx: ^Build_Context($M), title: string, content: Widget(M), detached: bool, toggle_dock: M) -> Widget(M) {
	head := titlebar(ctx,title,{button(ctx,"Dock" if detached else "Detach",toggle_dock,variant=.Outline)})
	return column(ctx,{head,content},ctx.theme.space.sm,align=.Stretch)
}

tab_bar :: proc(ctx: ^Build_Context($M), entries: []Choice(M), group: core.ID, reorder: proc(int,int) -> M,
	detach: Maybe(M) = nil) -> Widget(M) {
	bar := tabs(ctx,entries,group)
	for &child,i in bar.children { child.on_reorder,child.drag_index = reorder,i }
	if action,ok := detach.?; ok { return row(ctx,{bar,button(ctx,"Detach tab",action,variant=.Outline)},ctx.theme.space.sm) }
	return bar
}
