package cnc_ui

import sdl "vendor:sdl3"

CANVAS_SHADER_FORMATS :: sdl.GPUShaderFormat{.MSL, .SPIRV}

// Generate each .spv with glslangValidator -V canvas.<stage> -o canvas.<stage>.spv.
@(private)
create_canvas_pipeline :: proc(device: ^sdl.GPUDevice, format: sdl.GPUTextureFormat) -> ^sdl.GPUGraphicsPipeline {
	formats := sdl.GetGPUShaderFormats(device)
	shader_format: sdl.GPUShaderFormat
	vertex_bytes, fragment_bytes: []byte
	vertex_entry, fragment_entry: cstring
	if .MSL in formats {
		shader_format = {.MSL}
		vertex_bytes = #load("assets/canvas.metal")
		fragment_bytes = vertex_bytes
		vertex_entry, fragment_entry = "canvas_vertex", "canvas_fragment"
	} else {
		shader_format = {.SPIRV}
		vertex_bytes = #load("assets/canvas.vert.spv")
		fragment_bytes = #load("assets/canvas.frag.spv")
		vertex_entry, fragment_entry = "main", "main"
	}

	vertex := sdl.CreateGPUShader(device, {
		code_size = uint(len(vertex_bytes)), code = raw_data(vertex_bytes), entrypoint = vertex_entry,
		format = shader_format, stage = .VERTEX,
	})
	if vertex == nil { return nil }
	defer sdl.ReleaseGPUShader(device, vertex)
	fragment := sdl.CreateGPUShader(device, {
		code_size = uint(len(fragment_bytes)), code = raw_data(fragment_bytes), entrypoint = fragment_entry,
		format = shader_format, stage = .FRAGMENT, num_samplers = 1,
	})
	if fragment == nil { return nil }
	defer sdl.ReleaseGPUShader(device, fragment)

	buffer := sdl.GPUVertexBufferDescription{pitch = size_of(GPU_Vertex), input_rate = .VERTEX}
	attributes := [?]sdl.GPUVertexAttribute{
		{location = 0, format = .FLOAT2, offset = u32(offset_of(GPU_Vertex, position))},
		{location = 1, format = .FLOAT3, offset = u32(offset_of(GPU_Vertex, uv_mode))},
		{location = 2, format = .UBYTE4_NORM, offset = u32(offset_of(GPU_Vertex, color))},
	}
	target := sdl.GPUColorTargetDescription{
		format = format,
		blend_state = {
			src_color_blendfactor = .ONE,
			dst_color_blendfactor = .ONE_MINUS_SRC_ALPHA,
			color_blend_op = .ADD,
			src_alpha_blendfactor = .ONE,
			dst_alpha_blendfactor = .ONE_MINUS_SRC_ALPHA,
			alpha_blend_op = .ADD,
			enable_blend = true,
		},
	}
	return sdl.CreateGPUGraphicsPipeline(device, {
		vertex_shader = vertex,
		fragment_shader = fragment,
		vertex_input_state = {
			vertex_buffer_descriptions = &buffer, num_vertex_buffers = 1,
			vertex_attributes = &attributes[0], num_vertex_attributes = len(attributes),
		},
		primitive_type = .TRIANGLELIST,
		target_info = {color_target_descriptions = &target, num_color_targets = 1},
	})
}
