package lve
import "core:fmt"

import glm "core:math/linalg/glsl"
import "core:mem"
import "vendor:glfw"
import vk "vendor:vulkan"
Simple_Push_Constant_Data :: struct #min_field_align(16) {
	offset: glm.vec2,
	color:  glm.vec3,
}

//using could be useful here but for now ill keep it 1 to 1 with tutorial
First_App :: struct {
	width:           int,
	height:          int,
	window:          Window,
	pipeline:        Pipeline,
	pipeline_layout: vk.PipelineLayout,
	device:          Device,
	swap_chain:      Swap_Chain,
	model:           Model,
	command_buffers: [dynamic]vk.CommandBuffer,
	allocator:       mem.Allocator,
}
first_app_init :: proc(w: int, h: int, allocator := context.allocator) -> ^First_App {
	temp := new(First_App, allocator)
	temp.width = w
	temp.height = h
	temp.allocator = allocator
	temp.window = window_init(w, h, "Hellope Vulkan!")
	// temp.window now lives at its final, stable address (inside the
	// heap-allocated First_App), so it's safe to hand GLFW a pointer to it.
	glfw.SetWindowUserPointer(temp.window.handle, &temp.window)
	temp.command_buffers = make([dynamic]vk.CommandBuffer)
	temp.device = device_init(&temp.window)

	create_pipeline_layout(temp)
	recreate_swap_chain(temp)
	load_models(temp)
	create_command_buffers(temp)
	return temp
}

load_models :: proc(app: ^First_App) {
	vertices := [3]Vertex {
		{{0.0, -0.5}, {1.0, 0.0, 0.0}},
		{{0.5, 0.5}, {0.0, 1.0, 0.0}},
		{{-0.5, 0.5}, {0.0, 0.0, 1.0}},
	}
	app.model = model_init(&app.device, vertices[:])
}
create_pipeline_layout :: proc(app: ^First_App) {
	push_constant_range: vk.PushConstantRange
	push_constant_range.stageFlags = {.VERTEX, .FRAGMENT}
	push_constant_range.offset = 0
	push_constant_range.size = size_of(Simple_Push_Constant_Data)
	pipeline_layout_info: vk.PipelineLayoutCreateInfo
	pipeline_layout_info.sType = .PIPELINE_LAYOUT_CREATE_INFO
	pipeline_layout_info.setLayoutCount = 0
	pipeline_layout_info.pSetLayouts = nil
	pipeline_layout_info.pushConstantRangeCount = 1
	pipeline_layout_info.pPushConstantRanges = &push_constant_range
	if vk.CreatePipelineLayout(
		   app.device.logical_device,
		   &pipeline_layout_info,
		   nil,
		   &app.pipeline_layout,
	   ) !=
	   .SUCCESS {
		fmt.eprintln("failed to create pipline layout")
	}
}
sierpinski :: proc(
	app: ^First_App,
	verts: ^[dynamic]Vertex,
	depth: int,
	left, right, top: glm.vec2,
) {
	if depth <= 0 {
		append(verts, Vertex{position = top})
		append(verts, Vertex{position = right})
		append(verts, Vertex{position = left})
	} else {
		left_top := .5 * (left + top)
		right_top := .5 * (right + top)
		left_right := .5 * (left + right)
		sierpinski(app, verts, depth - 1, left, left_right, left_top)
		sierpinski(app, verts, depth - 1, left_right, right, right_top)
		sierpinski(app, verts, depth - 1, left_top, right_top, top)
	}
}
create_pipeline :: proc(app: ^First_App) {
	// Recreating the pipeline (e.g. after a swap chain resize) would
	// otherwise leak the previous shader modules and VkPipeline.
	pipeline_destroy(&app.pipeline)

	pipeline_config: Pipeline_Config_Info
	default_pipeline_config(&pipeline_config)
	pipeline_config.render_pass = get_render_pass(&app.swap_chain)
	pipeline_config.pipeline_layout = app.pipeline_layout
	app.pipeline = pipeline_init(
		&app.device,
		"./shaders/simple_shader.vert.spv",
		"./shaders/simple_shader.frag.spv",
		&pipeline_config,
	)

}
first_app_should_close :: proc(app: ^First_App) -> bool {
	return bool(glfw.WindowShouldClose(app.window.handle))
}
first_app_run :: proc(app: ^First_App) {
	for !first_app_should_close(app) {
		glfw.PollEvents()
		draw_frame(app)
	}
}
create_command_buffers :: proc(app: ^First_App) {
	resize(&app.command_buffers, get_image_count(&app.swap_chain))
	alloc_info: vk.CommandBufferAllocateInfo = {}
	alloc_info.sType = .COMMAND_BUFFER_ALLOCATE_INFO
	alloc_info.level = .PRIMARY
	alloc_info.commandPool = app.device.command_pool
	alloc_info.commandBufferCount = u32(len(app.command_buffers))
	if vk.AllocateCommandBuffers(
		   app.device.logical_device,
		   &alloc_info,
		   raw_data(app.command_buffers),
	   ) !=
	   .SUCCESS {
		fmt.eprintln("failed to allocate command buffers")
	}
}
free_command_buffers :: proc(app: ^First_App) {
	vk.FreeCommandBuffers(
		app.device.logical_device,
		app.device.command_pool,
		u32(len(app.command_buffers)),
		raw_data(app.command_buffers),
	)
	clear(&app.command_buffers)
}

// Tears down every resource owned by First_App, in reverse order of
// creation, then frees the First_App itself. Must be called exactly once,
// after the render loop (first_app_run) has returned.
first_app_destroy :: proc(app: ^First_App) {
	vk.DeviceWaitIdle(app.device.logical_device)

	free_command_buffers(app)
	delete(app.command_buffers)

	pipeline_destroy(&app.pipeline)
	vk.DestroyPipelineLayout(app.device.logical_device, app.pipeline_layout, nil)
	model_destroy(&app.model)
	swap_chain_destroy(&app.swap_chain)
	device_destroy(&app.device)
	window_destroy(&app.window)

	free(app, app.allocator)
}
record_command_buffer :: proc(app: ^First_App, image_index: int) {
	@static
	frame := 0
	frame = (frame + 1) % 1000
	begin_info: vk.CommandBufferBeginInfo = {}
	begin_info.sType = .COMMAND_BUFFER_BEGIN_INFO

	if vk.BeginCommandBuffer(app.command_buffers[image_index], &begin_info) != .SUCCESS {
		fmt.eprintln("failed to being recording command buffer")
	}

	render_pass_info: vk.RenderPassBeginInfo = {}
	render_pass_info.sType = .RENDER_PASS_BEGIN_INFO
	render_pass_info.renderPass = get_render_pass(&app.swap_chain)
	render_pass_info.framebuffer = get_frame_buffer(&app.swap_chain, image_index)
	render_pass_info.renderArea.offset = {0, 0}
	render_pass_info.renderArea.extent = get_swap_chain_extent(&app.swap_chain)

	clear_values: [2]vk.ClearValue
	clear_values[0].color = {
		float32 = {0.01, 0.1, 0.1, 1.0},
	}
	clear_values[1].depthStencil = {1.0, 0}
	render_pass_info.clearValueCount = u32(len(clear_values))
	render_pass_info.pClearValues = raw_data(&clear_values)
	vk.CmdBeginRenderPass(app.command_buffers[image_index], &render_pass_info, .INLINE)

	viewport: vk.Viewport
	viewport.x = 0.0
	viewport.y = 0.0
	viewport.width = f32(get_width(app.swap_chain))
	viewport.height = f32(get_height(app.swap_chain))
	viewport.minDepth = 0.0
	viewport.maxDepth = 1.0

	scissor := vk.Rect2D{{0, 0}, get_swap_chain_extent(&app.swap_chain)}
	vk.CmdSetViewport(app.command_buffers[image_index], 0, 1, &viewport)

	vk.CmdSetScissor(app.command_buffers[image_index], 0, 1, &scissor)


	pipeline_bind(&app.pipeline, app.command_buffers[image_index])
	model_bind(&app.model, app.command_buffers[image_index])

	for j := 0; j < 4; j += 1 {
		push: Simple_Push_Constant_Data
		push.offset = {0.0 + f32(frame) * 0.002, -0.4 + f32(j) * 0.25}
		push.color = {0.0, 0.0, 0.2 + 0.2 * f32(j)}
		vk.CmdPushConstants(
			app.command_buffers[image_index],
			app.pipeline_layout,
			{.VERTEX, .FRAGMENT},
			0,
			size_of(Simple_Push_Constant_Data),
			&push,
		)

		model_draw(&app.model, app.command_buffers[image_index])
	}

	vk.CmdEndRenderPass(app.command_buffers[image_index])
	if vk.EndCommandBuffer(app.command_buffers[image_index]) != .SUCCESS {
		fmt.eprintln("failed to end command buffer")
	}
}
recreate_swap_chain :: proc(app: ^First_App) {
	extent := get_extent(app.window)
	for extent.width == 0 || extent.height == 0 {
		extent = get_extent(app.window)
		glfw.WaitEvents()
	}
	vk.DeviceWaitIdle(app.device.logical_device)
	if app.swap_chain.device == nil {
		app.swap_chain = swap_chain_init(&app.device, extent)
	} else {
		app.swap_chain = swap_chain_init(&app.device, extent, &app.swap_chain)
		if len(app.swap_chain.swap_chain_images) != len(app.command_buffers) {
			free_command_buffers(app)
			create_command_buffers(app)
		}
	}
	create_pipeline(app)
}

draw_frame :: proc(app: ^First_App) {
	image_index: u32
	result := acquire_next_image(&app.swap_chain, &image_index)
	if result == .ERROR_OUT_OF_DATE_KHR {
		recreate_swap_chain(app)
		return
	}
	if result != .SUCCESS && result != .SUBOPTIMAL_KHR {
		fmt.eprintln("failed to acquire next swapchain image")
	}

	record_command_buffer(app, int(image_index))
	result = submit_command_buffers(&app.swap_chain, raw_data(app.command_buffers), &image_index)
	if result == .ERROR_OUT_OF_DATE_KHR ||
	   result == .SUBOPTIMAL_KHR ||
	   app.window.frame_buffer_resized {
		recreate_swap_chain(app)
		return
	}

	if result != .SUCCESS {
		fmt.eprintln("failed to submit command buffers")
	}
}
