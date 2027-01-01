#+build !js
package rendering

import "core:testing"

@(test)
drawable_timeout_is_bounded_and_recovers :: proc(t:^testing.T) {
	s := Schedule{dirty=true}
	testing.expect_value(t,poll(&s,10),.Begin)
	testing.expect(t,pending(&s,10,16))
	testing.expect_value(t,poll(&s,20),.Begin)
	testing.expect(t,!pending(&s,20,16))
	testing.expect(t,!allow_snapshot(&s,41) && allow_snapshot(&s,42))
	testing.expect_value(t,poll(&s,42),.Begin)
	testing.expect(t,acquired(&s,42,16,false) && s.fallback)
	s.dirty=true
	testing.expect_value(t,poll(&s,45),.Prefetch)
	testing.expect_value(t,poll(&s,46),.Sleep)
	testing.expect_value(t,poll(&s,58),.Begin)
	testing.expect(t,acquired(&s,58,16,true) && !s.fallback)
}

@(test)
reveal_coalesces_and_close_stops_acquisition :: proc(t:^testing.T) {
	s := Schedule{dirty=true}
	_ = pending(&s,10,16)
	testing.expect(t,visibility(&s,false))
	testing.expect_value(t,poll(&s,50),.Sleep)
	testing.expect(t,visibility(&s,true))
	testing.expect(t,!visibility(&s,true))
	testing.expect_value(t,poll(&s,51),.Begin)
	testing.expect_value(t,poll(&s,52),.Sleep)
	_ = pending(&s,53,16)
	s.closing=true
	testing.expect_value(t,poll(&s,100),.Sleep)
}
