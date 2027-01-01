package rendering

// Bound raster work in logical points and the RGBA backing store to 6 MiB.
snapshot_fits :: proc(w, h, pixel_width, pixel_height: i32) -> bool {
	return w > 0 && h > 0 && pixel_width > 0 && pixel_height > 0 &&
	       i64(w)*i64(h) <= 768*768 && i64(pixel_width)*i64(pixel_height) <= 1536*1024
}

Redraw_Burst :: struct {
	start_ms: u64,
	draws: int,
}

// Each window owns its burst. Only actual draws count. On the fifth draw
// within 160 ms the presenter should attempt GPU promotion.
record_redraw :: proc(burst: ^Redraw_Burst, now_ms: u64) -> bool {
	if burst.draws == 0 || now_ms - burst.start_ms > 160 {
		burst^ = {start_ms = now_ms}
	}
	burst.draws += 1
	return burst.draws >= 5
}

// A policy belongs to one window. Only completed snapshots feed the next
// decision. A static scene never needs an extra draw just to switch paths.
Policy :: struct {
	burst: Redraw_Burst,
	last_sample_ms: u64,
	over_budget: int,
	dense_pressure: bool,
}

Snapshot :: struct {
	commands: int,
	raster_ns: u64,
	refresh_hz: f32,
}

observe :: proc(policy: ^Policy, sample: Snapshot, now_ms: u64) {
	hz := sample.refresh_hz if sample.refresh_hz > 0 else 60
	// Reserve 30% for input, layout and submission. Ignore isolated spikes.
	if now_ms - policy.last_sample_ms > 500 { policy.over_budget = 0 }
	cost := f64(sample.raster_ns)*f64(hz)
	if cost >= 700_000_000 {
		policy.over_budget += 1
	} else {
		policy.over_budget = 0
	}
	// Cheap icon grids have hundreds of commands. Only shorten the
	// response for dense scenes if the raster itself uses half a frame.
	policy.dense_pressure = sample.commands >= 500 && cost >= 500_000_000
	policy.last_sample_ms = now_ms
}

// Called once per new frame, never when polling an outstanding drawable.
use_gpu :: proc(policy: ^Policy, now_ms: u64, animated: bool, w,h,pw,ph: i32) -> bool {
	if animated || !snapshot_fits(w,h,pw,ph) { return true }
	if now_ms - policy.last_sample_ms <= 500 && (policy.dense_pressure || policy.over_budget >= 2) {
		return true
	}
	return record_redraw(&policy.burst,now_ms)
}
