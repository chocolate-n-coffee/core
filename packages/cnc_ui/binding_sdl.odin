package cnc_ui

import app "cnc:application"
import core "cnc:cnc_core"

bind_canvas :: proc(target: ^app.Canvas, canvas: ^Canvas) {
	target.user, target.scale = canvas, canvas.gpu.scale
	if canvas.gpu.device == nil {
		target.begin_paint, target.end_paint = nil, nil
		return
	}
	target.begin_paint = proc(c: ^app.Canvas, span: ^core.Paint_Span, reuse: bool) -> bool {
		return begin_span(&(cast(^Canvas)c.user).gpu, span, reuse)
	}
	target.end_paint = proc(c: ^app.Canvas, span: ^core.Paint_Span) {
		end_span(&(cast(^Canvas)c.user).gpu, span)
	}
}

canvas_batch_count :: proc(canvas: ^Canvas) -> int {
	return len(canvas.gpu.batches)
}
