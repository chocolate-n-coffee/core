package application

import core "cnc:cnc_core"

attachment :: proc(ctx: ^Build_Context($M), name, detail: string, open, remove: M) -> Widget(M) {
	return item(ctx,name,detail,icon(ctx,.File),button_group(ctx,{button(ctx,"Open",open),button(ctx,"Remove",remove,variant=.Ghost)}))
}

bubble :: proc(ctx: ^Build_Context($M), content: Widget(M), outgoing := false) -> Widget(M) {
	box := card(ctx,{content})
	if outgoing { box.background = ctx.theme.colors.hover }
	return column(ctx,{box},align=.End if outgoing else .Start)
}

message :: proc(ctx: ^Build_Context($M), author, body, timestamp: string, outgoing := false) -> Widget(M) {
	head := row(ctx,{text(ctx,author),typography(ctx,timestamp,.Caption)},ctx.theme.space.sm)
	return bubble(ctx,column(ctx,{head,text(ctx,body,wrap=true)},ctx.theme.space.xs),outgoing)
}

message_scroller :: proc(ctx: ^Build_Context($M), messages: []Widget(M), follow: bool, key: core.ID = 0) -> Widget(M) {
	node := scroll_view(ctx,column(ctx,messages,ctx.theme.space.sm,align=.Stretch),key)
	node.follow_end = follow
	return node
}

marker :: proc(ctx: ^Build_Context($M), title: string) -> Widget(M) {
	return row(ctx,{separator(ctx),typography(ctx,title,.Caption),separator(ctx)},ctx.theme.space.sm)
}

Question :: struct($M:typeid) { prompt: string, choices: []Choice(M), group: core.ID, multiple: bool }
questionnaire :: proc(ctx: ^Build_Context($M), questions: []Question(M), submit: M) -> Widget(M) {
	items := make([]Widget(M),len(questions)+1,ctx.allocator)
	complete := len(questions)>0
	for q,i in questions {
		answered := false
		for option in q.choices { answered ||= option.selected }
		complete &&= answered
		control := toggle_group(ctx,q.choices) if q.multiple else radio_group(ctx,q.choices,q.group)
		items[i] = field(ctx,q.prompt,control)
	}
	items[len(questions)] = button(ctx,"Submit",submit,variant=.Primary,disabled=!complete)
	return column(ctx,items,ctx.theme.space.md,align=.Stretch)
}

Trace_Step :: struct($M:typeid) { title, detail, duration: string, open: bool, toggle: M, tone: Tone }
trace :: proc(ctx: ^Build_Context($M), steps: []Trace_Step(M)) -> Widget(M) {
	items := make([]Widget(M),len(steps),ctx.allocator)
	for step,i in steps {
		title := row(ctx,{sized(button(ctx,step.title,step.toggle,variant=.Ghost,selected=step.open),core.grow()),kbd(ctx,step.duration)},ctx.theme.space.sm)
		items[i] = collapsible(ctx,title,alert(ctx,step.title,step.detail,step.tone),step.open)
	}
	return column(ctx,items,ctx.theme.space.xs,align=.Stretch)
}
