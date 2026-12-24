// Example component plugin. Both hosts use the same semantic description
// and painter. The web host can batch these primitives with its parent.
package charts

import app "cnc:application"
import core "cnc:cnc_core"
import theme "cnc:cnc_theme"
import "core:strings"

meter :: proc(ctx: ^app.Build_Context($M), value: f32, description: string) -> app.Widget(M) {
	fraction := new(f32,ctx.allocator)
	fraction^ = clamp(value,0,1)
	node := app.sized(app.custom_canvas(ctx,paint,fraction),core.grow(),core.fixed(18))
	node.label = strings.clone(description,ctx.allocator)
	return app.on_surface(node,.Canvas)
}

@(private)
paint :: proc(c: ^app.Canvas, r: core.Rect, t: ^theme.Theme, data: rawptr) {
	step := r.w / 10
	for i in 0..<10 {
		color := t.colors.accent if f32(i) < (cast(^f32)data)^*10 else t.colors.border
		c->fill_rounded({r.x+f32(i)*step,r.y,max(0,step-3),r.h},3,color)
	}
}
