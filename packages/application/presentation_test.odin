#+build !js
package application

import "core:testing"

@(test)
light_budget_respects_logical_and_pixel_bounds :: proc(t: ^testing.T) {
	testing.expect(t,snapshot_fits(480,640,960,1280))
	testing.expect(t,!snapshot_fits(1080,720,1080,720))
	testing.expect(t,!snapshot_fits(760,680,1520,1360))
	testing.expect(t,!snapshot_fits(0,0,0,0))
}

@(test)
light_burst_requires_sustained_redraws :: proc(t: ^testing.T) {
	light: Redraw_Burst
	for i in 0..<10 { testing.expect(t,!record_redraw(&light,u64(i*200))) }
	for i in 1..<5 { testing.expect(t,record_redraw(&light,1800+u64(i*16))==(i==4)) }
}

@(test)
snapshot_limits_are_inclusive :: proc(t: ^testing.T) {
	testing.expect(t, snapshot_fits(768, 768, 1536, 1024))
	testing.expect(t, !snapshot_fits(769, 768, 1536, 1024))
	testing.expect(t, !snapshot_fits(768, 768, 1536, 1025))
	testing.expect(t, !snapshot_fits(1, 1, max(i32), max(i32)))
	for elapsed in ([2]u64{160, 161}) {
		burst: Redraw_Burst
		for _ in 0..<4 { testing.expect(t, !record_redraw(&burst, 100)) }
		testing.expect_value(t, record_redraw(&burst, 100 + elapsed), elapsed == 160)
	}
}
