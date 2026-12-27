#+build !js
package floating

import "core:testing"
import ui "cnc:components"
import theme "cnc:cnc_theme"

@(test)
floating_controls_keep_actions_and_keys :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	ctx := ui.Build_Context(int){allocator=context.temp_allocator,theme=theme.LIGHT}
	nav := sidebar(&ctx,"ROOMS",{{label="Team",message=7,key=2,selected=true}},44)
	testing.expect(t,nav.glass_radius != nil && nav.sidebar != nil)
	list := nav.children[1]
	testing.expect(t,list.key == 44 && list.children[0].children[0].on_press == 7)
	change := proc(value:string) -> int { return len(value) }
	heights: [4]f32
	for draft,i in ([4]string{"  ","a\nb","1\n2\n3\n4\n5","1\n2\n3\n4\n5\n6"}) {
		view := composer(&ctx,draft,change,9,45)
		testing.expect(t,view.glass_radius != nil)
		controls := view.children[0].children
		field,send := controls[0],controls[1]
		testing.expect(t,field.key == 45 && field.multiline && field.on_text("abc") == 3)
		testing.expect(t,send.on_press == 9 && send.disabled == (i==0))
		heights[i] = field.box.height.value
	}
	testing.expect(t,heights[0] < heights[1] && heights[1] < heights[2] && heights[2] == heights[3])
}
