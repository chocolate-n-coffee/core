package application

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
