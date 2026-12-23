package cnc_ui

import "core:testing"

@(test)
light_budget_respects_logical_and_pixel_bounds :: proc(t: ^testing.T) {
	testing.expect(t,light_size(480,640,960,1280))
	testing.expect(t,!light_size(1080,720,1080,720))
	testing.expect(t,!light_size(760,680,1520,1360))
	testing.expect(t,!light_size(0,0,0,0))
}

@(test)
light_burst_requires_sustained_redraws :: proc(t: ^testing.T) {
	light: Light_Surface
	for i in 0..<10 { testing.expect(t,!light_busy(&light,u64(i*200))) }
	for i in 1..<5 { testing.expect(t,light_busy(&light,1800+u64(i*16))==(i==4)) }
}
