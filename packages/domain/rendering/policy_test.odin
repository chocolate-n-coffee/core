#+build !js
package rendering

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

@(test)
promotion_uses_recent_work_per_window :: proc(t: ^testing.T) {
	a,b: Policy
	observe(&a,{commands=500,raster_ns=9_000_000},10)
	observe(&b,{commands=499,raster_ns=9_000_000},10)
	testing.expect(t,use_gpu(&a,11,false,200,200,400,400))
	testing.expect(t,!use_gpu(&b,11,false,200,200,400,400))
	testing.expect(t,!use_gpu(&a,511,false,200,200,400,400))
	testing.expect(t,use_gpu(&b,12,true,200,200,400,400))
	testing.expect(t,use_gpu(&b,13,false,1080,720,1080,720))
}

@(test)
raster_pressure_depends_on_refresh_and_recovers :: proc(t: ^testing.T) {
	for hz in ([3]f32{0,60,120}) {
		p: Policy
		sample := Snapshot{raster_ns=7_000_000,refresh_hz=hz}
		observe(&p,sample,10)
		testing.expect(t,!use_gpu(&p,11,false,200,200,400,400))
		observe(&p,sample,30)
		testing.expect_value(t,use_gpu(&p,31,false,200,200,400,400),hz==120)
		observe(&p,{},40)
		testing.expect(t,!use_gpu(&p,41,false,200,200,400,400))
		observe(&p,sample,50)
		observe(&p,sample,600)
		testing.expect(t,!use_gpu(&p,601,false,200,200,400,400))
	}
}


@(test)
cheap_dense_snapshot_stays_light :: proc(t: ^testing.T) {
	p: Policy
	observe(&p,{commands=900,raster_ns=1_000_000,refresh_hz=120},10)
	testing.expect(t,!use_gpu(&p,20,false,896,640,896,640))
	observe(&p,{commands=500,raster_ns=5_000_000,refresh_hz=120},30)
	testing.expect(t,use_gpu(&p,40,false,896,640,896,640))
}
