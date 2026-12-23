package cnc_ui

import "core:c"
import core "cnc:cnc_core"
import "core:math"
import sdl "vendor:sdl3"
import ttf "vendor:sdl3/ttf"

GPU_Vertex :: struct {
	position: [2]f32,
	uv_mode: [3]f32,
	color: Color,
}

GPU_Batch :: struct {
	texture: ^sdl.GPUTexture,
	clip: sdl.Rect,
	first, count: u32,
}

GPU_Canvas :: struct {
	device: ^sdl.GPUDevice,
	window: ^sdl.Window,
	command: ^sdl.GPUCommandBuffer,
	target: ^sdl.GPUTexture,
	pipeline: ^sdl.GPUGraphicsPipeline,
	sampler: ^sdl.GPUSampler,
	white: ^sdl.GPUTexture,
	buffer: ^sdl.GPUBuffer,
	upload: ^sdl.GPUTransferBuffer,
	buffer_capacity: u32,
	extent, clip: sdl.Rect,
	scale: f32,
	vertices: [dynamic]GPU_Vertex,
	batches: [dynamic]GPU_Batch,
	frame_text: [dynamic]^ttf.Text,
	text_engines: [4]^ttf.TextEngine,
	previous_vertices: [dynamic]GPU_Vertex,
	previous_batches: [dynamic]GPU_Batch,
	frame, generation: u64,
	recorded: bool,
}

init_gpu_canvas :: proc(canvas: ^Canvas, window: ^sdl.Window, secondary_font: []byte, frames_in_flight: u32 = 1) -> (ok: bool) {
	defer if !ok { cleanup_canvas_failure(canvas) }
	gpu := &canvas.gpu
	gpu.device = sdl.CreateGPUDevice(CANVAS_SHADER_FORMATS, ODIN_DEBUG, nil)
	if gpu.device == nil { return false }
	if !sdl.ClaimWindowForGPUDevice(gpu.device, window) { return false }
	gpu.window = window
	if frames_in_flight != 2 && !sdl.SetGPUAllowedFramesInFlight(gpu.device,frames_in_flight) { return false }
	gpu.pipeline = create_canvas_pipeline(gpu.device, sdl.GetGPUSwapchainTextureFormat(gpu.device, window))
	if gpu.pipeline == nil { return false }
	gpu.sampler = sdl.CreateGPUSampler(gpu.device, {
		min_filter = .LINEAR,
		mag_filter = .LINEAR,
		mipmap_mode = .NEAREST,
		address_mode_u = .CLAMP_TO_EDGE,
		address_mode_v = .CLAMP_TO_EDGE,
		address_mode_w = .CLAMP_TO_EDGE,
	})
	if gpu.sampler == nil || !init_gpu_white(gpu) || !init_canvas_fonts(canvas, secondary_font) {
		return false
	}
	return true
}

@(private)
destroy_gpu_canvas :: proc(gpu: ^GPU_Canvas) {
	if gpu.buffer != nil { sdl.ReleaseGPUBuffer(gpu.device, gpu.buffer) }
	if gpu.upload != nil { sdl.ReleaseGPUTransferBuffer(gpu.device, gpu.upload) }
	if gpu.pipeline != nil { sdl.ReleaseGPUGraphicsPipeline(gpu.device, gpu.pipeline) }
	if gpu.sampler != nil { sdl.ReleaseGPUSampler(gpu.device, gpu.sampler) }
	if gpu.white != nil { sdl.ReleaseGPUTexture(gpu.device, gpu.white) }
	if gpu.window != nil { sdl.ReleaseWindowFromGPUDevice(gpu.device, gpu.window) }
	sdl.DestroyGPUDevice(gpu.device)
	delete(gpu.vertices)
	delete(gpu.batches)
	delete(gpu.frame_text)
	delete(gpu.previous_vertices)
	delete(gpu.previous_batches)
}

@(private)
init_gpu_white :: proc(gpu: ^GPU_Canvas) -> bool {
	gpu.white = sdl.CreateGPUTexture(gpu.device, {
		type = .D2, format = .R8G8B8A8_UNORM, usage = {.SAMPLER},
		width = 1, height = 1, layer_count_or_depth = 1, num_levels = 1,
	})
	if gpu.white == nil { return false }

	upload := sdl.CreateGPUTransferBuffer(gpu.device, {usage = .UPLOAD, size = 4})
	if upload == nil { return false }
	defer sdl.ReleaseGPUTransferBuffer(gpu.device, upload)
	white := cast(^Color)sdl.MapGPUTransferBuffer(gpu.device, upload, false)
	if white == nil { return false }
	white^ = rgb(255, 255, 255)
	sdl.UnmapGPUTransferBuffer(gpu.device, upload)

	command := sdl.AcquireGPUCommandBuffer(gpu.device)
	if command == nil { return false }
	pass := sdl.BeginGPUCopyPass(command)
	sdl.UploadToGPUTexture(pass, {transfer_buffer = upload},
		{texture = gpu.white, w = 1, h = 1, d = 1}, false)
	sdl.EndGPUCopyPass(pass)
	return sdl.SubmitGPUCommandBuffer(command)
}

begin_gpu_frame :: proc(canvas: ^Canvas, scale: f32) -> Maybe(Rect) {
	gpu := &canvas.gpu
	if gpu.device == nil || gpu.command != nil { return nil }
	command := sdl.AcquireGPUCommandBuffer(gpu.device)
	if command == nil {
		sdl.Log("CNC acquire GPU command buffer: %s", sdl.GetError())
		return nil
	}
	w, h: u32
	if !sdl.WaitAndAcquireGPUSwapchainTexture(command, gpu.window, &gpu.target, &w, &h) {
		sdl.Log("CNC acquire swapchain: %s", sdl.GetError())
		_ = sdl.CancelGPUCommandBuffer(command)
		return nil
	}
	if gpu.target == nil {
		_ = sdl.CancelGPUCommandBuffer(command)
		return nil
	}
	gpu.command = command
	gpu.frame += 1
	if gpu.extent.w != c.int(w) || gpu.extent.h != c.int(h) || gpu.scale != scale {
		gpu.generation += 1
	}
	gpu.extent = {0, 0, c.int(w), c.int(h)}
	gpu.clip = gpu.extent
	gpu.scale = scale if scale > 0 else 1
	return Rect{0, 0, f32(w) / gpu.scale, f32(h) / gpu.scale}
}

end_gpu_frame :: proc(canvas: ^Canvas) {
	gpu := &canvas.gpu
	if gpu.command == nil { return }
	if !encode_gpu_frame(gpu) {
		sdl.Log("CNC encode GPU frame: %s", sdl.GetError())
	}
	if !sdl.SubmitGPUCommandBuffer(gpu.command) {
		sdl.Log("CNC submit GPU frame: %s", sdl.GetError())
	}
	gpu.command = nil
	gpu.target = nil
	clear_gpu_text(gpu)
	if gpu.recorded {
		gpu.previous_vertices, gpu.vertices = gpu.vertices, gpu.previous_vertices
		gpu.previous_batches, gpu.batches = gpu.batches, gpu.previous_batches
		gpu.recorded = false
	}
	clear(&gpu.vertices)
	clear(&gpu.batches)
}

@(private)
clear_gpu_text :: proc(gpu: ^GPU_Canvas) {
	for label in gpu.frame_text { ttf.DestroyText(label) }
	clear(&gpu.frame_text)
}

@(private)
set_gpu_clip :: proc(gpu: ^GPU_Canvas, rect: Rect) {
	scale := gpu.scale
	w, h := f32(gpu.extent.w), f32(gpu.extent.h)
	x := clamp(math.floor(rect.x * scale), 0, w)
	y := clamp(math.floor(rect.y * scale), 0, h)
	right := clamp(math.ceil((rect.x + rect.w) * scale), x, w)
	bottom := clamp(math.ceil((rect.y + rect.h) * scale), y, h)
	gpu.clip = {c.int(x), c.int(y), c.int(right - x), c.int(bottom - y)}
	if rect.w <= 0 || rect.h <= 0 { gpu.clip.w = 0 }
}

@(private)
gpu_position :: proc(gpu: ^GPU_Canvas, x, y: f32) -> [2]f32 {
	return {2 * x / f32(gpu.extent.w) - 1, 1 - 2 * y / f32(gpu.extent.h)}
}

@(private)
gpu_fill :: proc(gpu: ^GPU_Canvas, rect: Rect, color: Color) {
	if gpu.command == nil || gpu.clip.w == 0 || gpu.clip.h == 0 { return }
	scale := gpu.scale
	x, y := rect.x * scale, rect.y * scale
	right, bottom := (rect.x + rect.w) * scale, (rect.y + rect.h) * scale
	a := GPU_Vertex{position = gpu_position(gpu, x, y), color = color}
	b := GPU_Vertex{position = gpu_position(gpu, right, y), color = color}
	corner := GPU_Vertex{position = gpu_position(gpu, right, bottom), color = color}
	d := GPU_Vertex{position = gpu_position(gpu, x, bottom), color = color}
	gpu_batch(gpu, gpu.white, 6)
	append(&gpu.vertices, a, b, corner, a, corner, d)
}

@(private)
gpu_text :: proc(gpu: ^GPU_Canvas, label: ^ttf.Text, x, y: f32, color: Color) {
	if gpu.command == nil || gpu.clip.w == 0 || gpu.clip.h == 0 { return }
	sequence := ttf.GetGPUTextDrawData(label)
	origin_x, origin_y := x * gpu.scale, y * gpu.scale
	for ; sequence != nil; sequence = sequence.next {
		texture := sequence.atlas_texture
		if texture == nil { texture = gpu.white }
		gpu_batch(gpu, texture, u32(sequence.num_indices))
		for i in sequence.indices[:sequence.num_indices] {
			point := sequence.xy[i]
			vertex := GPU_Vertex{position = gpu_position(gpu, origin_x + point.x, origin_y - point.y), color = color}
			if sequence.uv != nil {
				uv := sequence.uv[i]
				vertex.uv_mode = {uv.x, uv.y, 1 if sequence.image_type == .COLOR else 0}
			}
			append(&gpu.vertices, vertex)
		}
	}
}

@(private)
gpu_batch :: proc(gpu: ^GPU_Canvas, texture: ^sdl.GPUTexture, count: u32) {
	if len(gpu.batches) > 0 {
		last := &gpu.batches[len(gpu.batches) - 1]
		if last.texture == texture && last.clip == gpu.clip {
			last.count += count
			return
		}
	}
	append(&gpu.batches, GPU_Batch{texture, gpu.clip, u32(len(gpu.vertices)), count})
}

@(private)
ensure_gpu_buffer :: proc(gpu: ^GPU_Canvas, bytes: u32) -> bool {
	if bytes <= gpu.buffer_capacity { return true }
	capacity := u32(max(u64(bytes), 65536, min(2 * u64(gpu.buffer_capacity), u64(max(u32)))))
	buffer := sdl.CreateGPUBuffer(gpu.device, {usage = {.VERTEX}, size = capacity})
	if buffer == nil { return false }
	upload := sdl.CreateGPUTransferBuffer(gpu.device, {usage = .UPLOAD, size = capacity})
	if upload == nil {
		sdl.ReleaseGPUBuffer(gpu.device, buffer)
		return false
	}
	if gpu.buffer != nil { sdl.ReleaseGPUBuffer(gpu.device, gpu.buffer) }
	if gpu.upload != nil { sdl.ReleaseGPUTransferBuffer(gpu.device, gpu.upload) }
	gpu.buffer, gpu.upload, gpu.buffer_capacity = buffer, upload, capacity
	return true
}

@(private)
encode_gpu_frame :: proc(gpu: ^GPU_Canvas) -> bool {
	bytes := u64(len(gpu.vertices)) * size_of(GPU_Vertex)
	if bytes > u64(max(u32)) { return sdl.SetError("Canvas vertex buffer exceeds SDL_GPU's size limit") }
	if bytes > 0 {
		if !ensure_gpu_buffer(gpu, u32(bytes)) { return false }
		mapped := cast([^]GPU_Vertex)sdl.MapGPUTransferBuffer(gpu.device, gpu.upload, true)
		if mapped == nil { return false }
		copy(mapped[:len(gpu.vertices)], gpu.vertices[:])
		sdl.UnmapGPUTransferBuffer(gpu.device, gpu.upload)

		copy_pass := sdl.BeginGPUCopyPass(gpu.command)
		sdl.UploadToGPUBuffer(copy_pass, {transfer_buffer = gpu.upload},
			{buffer = gpu.buffer, size = u32(bytes)}, true)
		sdl.EndGPUCopyPass(copy_pass)
	}

	target := sdl.GPUColorTargetInfo{
		texture = gpu.target, clear_color = {0, 0, 0, 1}, load_op = .CLEAR, store_op = .STORE,
	}
	pass := sdl.BeginGPURenderPass(gpu.command, &target, 1, nil)
	if bytes > 0 {
		sdl.BindGPUGraphicsPipeline(pass, gpu.pipeline)
		buffer := sdl.GPUBufferBinding{buffer = gpu.buffer}
		sdl.BindGPUVertexBuffers(pass, 0, &buffer, 1)
		for batch, index in gpu.batches {
			if index == 0 || gpu.batches[index-1].clip != batch.clip {
				sdl.SetGPUScissor(pass, batch.clip)
			}
			if index == 0 || gpu.batches[index-1].texture != batch.texture {
				binding := sdl.GPUTextureSamplerBinding{batch.texture, gpu.sampler}
				sdl.BindGPUFragmentSamplers(pass, 0, &binding, 1)
			}
			sdl.DrawGPUPrimitives(pass, batch.count, 1, batch.first, 0)
		}
	}
	sdl.EndGPURenderPass(pass)
	return true
}

// Reuse tessellation only. The swapchain still needs a complete frame, and
// texture bindings and scissor changes must follow the current draw order.
begin_span :: proc(gpu: ^GPU_Canvas, span: ^core.Paint_Span, reuse: bool) -> bool {
	old := span^
	span^ = {frame = gpu.frame, generation = gpu.generation,
		first = len(gpu.vertices), batch = max(0, len(gpu.batches) - 1)}
	if !reuse || old.frame + 1 != gpu.frame || old.generation != gpu.generation ||
	   old.end <= old.first || old.end > len(gpu.previous_vertices) { return false }

	// Adjacent widgets can share a batch. Copy only the overlapping vertices.
	for batch in gpu.previous_batches[old.batch:] {
		first := max(old.first, int(batch.first))
		end := min(old.end, int(batch.first + batch.count))
		if end <= first { continue }
		gpu_batch(gpu, batch.texture, u32(end - first))
		append(&gpu.vertices, ..gpu.previous_vertices[first:end])
		if end == old.end { break }
	}
	end_span(gpu, span)
	return true
}

end_span :: proc(gpu: ^GPU_Canvas, span: ^core.Paint_Span) {
	span.end = len(gpu.vertices)
	if span.end > span.first { gpu.recorded = true }
}
