package application

import "core:mem"
import "core:fmt"
import "base:runtime"
import "core:strings"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"

Build_Context :: struct($Message: typeid) {
	allocator: mem.Allocator,
	viewport: core.Rect,
	theme: theme.Theme,
	clock: Clock,
	scene: ^Retained_Scene(Message),
}

Kind :: enum {
	Empty, Container, Scaffold, Text, Button, Tab, Badge, Separator, Progress,
	Checkbox, Switch, Radio, Slider, Text_Field, Overlay, Virtual_List, Divider, Card, Menu_Item,
}

Widget :: struct($M: typeid) {
	kind: Kind,
	box: core.Box,
	children: []Widget(M),
	key: core.ID,
	label, display: string,
	sidebar: ^Sidebar_Spec(M),
	face: core.Typeface,
	font_size, line_height: f32,
	text_role: Maybe(theme.Text_Role),
	min_rows, max_rows: int,
	icons: Control_Icons,
	scroll_handle: ^Scroll_Handle,
	focus_handle: ^Focus_Handle,
	row_interaction: ^Row_Interaction,
	has_focus, move_focus: bool,
	suggestions: ^Suggestion_List(M),
	split: Maybe(Split_Options),
	wrap, selected, disabled, close_drawer, multiline: bool,
	variant: theme.Variant,
	foreground, background: Maybe(theme.Color),
	theme_override: Maybe(theme.Theme),
	value, step: f32,
	tab_group: core.ID,
	on_press: Maybe(M),
	on_value: proc(f32) -> M,
	on_text: proc(string) -> M,
	placeholder: string,
	digit_limit, drag_index: int,
	follow_end, code: bool,
	on_reorder: proc(int,int) -> M,
	hint: string,
	placement: Placement,
	modal: bool,
	on_dismiss: Maybe(M),
	on_context: Maybe(M),
	item_count: int,
	heights: ^core.Sum_Tree,
	revision: u64,
	item_height: f32,
	tile_revision: proc(first, count: int, data: rawptr) -> u64,
	item: proc(^Build_Context(M), int, rawptr) -> Widget(M),
	item_data: rawptr,
	paint: Paint,
	source: string,
	integration_id: string,
	retention: ^Subtree_Cache,
	surface_hint: Surface_Hint,
	glass_radius: Maybe(f32),
	panel: Maybe(theme.Panel_Style),
}

@(private)
children_in :: proc(ctx: ^Build_Context($M), children: []Widget(M)) -> []Widget(M) {
	items := make([]Widget(M), len(children), ctx.allocator)
	copy(items, children)
	return items
}

column :: proc(ctx: ^Build_Context($M), children: []Widget(M), gap: f32 = 0,
	padding: core.Insets = {}, align: core.Alignment = .Start) -> Widget(M) {
	return {kind = .Container, children = children_in(ctx, children),
		box = {gap = gap, padding = padding, align = align}}
}

row :: proc(ctx: ^Build_Context($M), children: []Widget(M), gap: f32 = 0,
	align: core.Alignment = .Center) -> Widget(M) {
	node := column(ctx, children, gap, align = align)
	node.box.flow = .Row
	return node
}

stack :: proc(ctx: ^Build_Context($M), children: []Widget(M), align: core.Alignment = .Stretch) -> Widget(M) {
	node := column(ctx, children, align = align)
	node.box.flow = .Stack
	return node
}

padding :: proc(ctx: ^Build_Context($M), all: f32, child: Widget(M)) -> Widget(M) {
	return column(ctx, {child}, padding = core.inset(all), align = .Stretch)
}

sized :: proc(child: Widget($M), width: core.Sizing, height := core.Sizing{}) -> Widget(M) {
	node := child
	node.box.width = width
	node.box.height = height
	return node
}

expanded :: proc(child: Widget($M), weight: f32 = 1) -> Widget(M) {
	return sized(child, core.grow(weight), core.grow(weight))
}

surface :: proc(child: Widget($M), background: theme.Color) -> Widget(M) {
	node := child
	node.background = background
	return node
}

// Replace the root surface only. Child surfaces and control identity stay intact.
glass :: proc(ctx: ^Build_Context($M), child: Widget(M), radius: f32 = -1) -> Widget(M) {
	node := child
	node.glass_radius = ctx.theme.radius.lg if radius < 0 else radius
	node.box.clip = true
	return node
}

theme_scope :: proc(child: Widget($M), tokens: theme.Theme) -> Widget(M) {
	node := child
	node.theme_override = tokens
	return node
}

theme_of :: proc(ctx: ^Build_Context($M)) -> theme.Theme { return ctx.theme }

@(private)
origin :: proc(ctx: ^Build_Context($M), loc: runtime.Source_Code_Location) -> string {
	when #config(CNC_DEV,false) {
		return fmt.aprintf("%s:%d",loc.file_path,loc.line,allocator=ctx.allocator)
	}
	return ""
}

text :: proc(ctx: ^Build_Context($M), value: string, size: f32 = 0, wrap := false,
	face := core.Typeface.UI, color: Maybe(theme.Color) = nil, loc := #caller_location) -> Widget(M) {
	return {kind = .Text, source = origin(ctx,loc), label = strings.clone(value, ctx.allocator), font_size = size,
		wrap = wrap, face = face, foreground = color}
}

button :: proc(ctx: ^Build_Context($M), label: string, on_press: M, key: core.ID = 0,
	variant: theme.Variant = .Default, selected := false, disabled := false,
	close_drawer := false, children: []Widget(M) = nil, loc := #caller_location) -> Widget(M) {
	return {kind = .Button, source = origin(ctx,loc), label = strings.clone(label, ctx.allocator), children = children_in(ctx, children),
		key = key, variant = variant, selected = selected, disabled = disabled,
		on_press = on_press, close_drawer = close_drawer, box = {align = .Stretch, justify = .Center}}
}

tab :: proc(ctx: ^Build_Context($M), label: string, on_press: M, group: core.ID,
	key: core.ID = 0, selected := false, disabled := false) -> Widget(M) {
	node := button(ctx, label, on_press, key, .Ghost, selected, disabled)
	node.kind = .Tab
	node.tab_group = group
	return node
}

scroll_view :: proc(ctx: ^Build_Context($M), child: Widget(M), key: core.ID = 0) -> Widget(M) {
	node := column(ctx, {child}, align = .Stretch)
	node.key = key
	node.box.scroll = true
	node.box.height = core.grow()
	return node
}

scaffold :: proc(ctx: ^Build_Context($M), body: Widget(M), top: Maybe(Widget(M)) = nil,
	navigation: Maybe(Widget(M)) = nil, inspector: Maybe(Widget(M)) = nil,
	status: Maybe(Widget(M)) = nil, presets := true) -> Widget(M) {
	return {kind = .Scaffold, children = children_in(ctx, {body, top.? or_else Widget(M){},
		navigation.? or_else Widget(M){}, inspector.? or_else Widget(M){}, status.? or_else Widget(M){}}),
		selected = presets}
}

styled :: proc(widget: Widget($M), role: theme.Text_Role) -> Widget(M) {
	result := widget
	result.text_role = role
	return result
}

panel :: proc(child: Widget($M), style: theme.Panel_Style) -> Widget(M) {
	node := child
	node.panel = style
	return node
}
