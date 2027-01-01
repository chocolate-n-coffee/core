#+build darwin
package cnc_app

import "core:testing"

@(test)
offline_cache_and_transport_limits :: proc(t: ^testing.T) {
	store,ok := store_open(":memory:")
	if !testing.expect(t,ok) { return }
	defer store_close(&store)
	testing.expect(t,store_put(store,"a'","abc"))
	testing.expect(t,store_put(store,"a'","café\x00z"))
	v,found := store_get(store,"a'")
	defer delete(v)
	testing.expect(t,found && v=="café\x00z")
	_,missing := store_get(store,"b")
	testing.expect(t,!missing)
	testing.expect(t,http_get("file:///dev/null",32).error!="")
	_,status := keychain(.Read,"","")
	testing.expect_value(t,status,i32(-50))
}

@(test)
frame_pacing_and_rolling_percentiles :: proc(t: ^testing.T) {
	s: Scheduler
	testing.expect(t,next_frame(&s,100,106,10)==4)
	testing.expect(t,next_frame(&s,110,143,10)==7)
	testing.expect(t,next_frame(&s,150,152,20)==18)
	for i in 1..=300 { record_cost(&s,u64(i)) }
	result := stats(&s)
	testing.expect(t,result.samples==240 && result.p50_ns==180 && result.p99_ns==298 && result.max_ns==300)
}

@(test)
core_text_resolves_system_font :: proc(t: ^testing.T) {
	bytes,ok := system_font("漢")
	defer delete(bytes)
	testing.expect(t,ok && len(bytes)>0)
}

@(test)
sidebar_refresh_deadline :: proc(t: ^testing.T) {
	// Allow enough time to acquire a drawable instead of scheduling two
	// nearly consecutive frames at the half-period boundary.
	for period in ([2]u64{16_666_666,8_333_332}) {
		half := period/2
		for phase in ([7]u64{0,period/4,half-1,half,half+1,period-1,period}) {
			delay := u64(refresh_delay(phase,period))
			testing.expect(t,delay>=period/4 && delay<period+period/4)
			testing.expect_value(t,(phase+delay)%period,half)
		}
	}
}
