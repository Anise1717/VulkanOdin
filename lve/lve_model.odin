package lve
import "base:intrinsics"
import glm "core:math/linalg/glsl"
import vk "vendor:vulkan"
Vertex :: struct {
	position: glm.vec2,
	color:    glm.vec3,
}
Model :: struct {
	using device:         ^Device,
	vertex_buffer:        vk.Buffer,
	vertex_buffer_memory: vk.DeviceMemory,
	vertex_count:         u32,
}
model_init :: proc(device: ^Device, vertices: []Vertex) -> Model {
	tmp := Model{}
	tmp.device = device
	create_vertex_buffers(&tmp, vertices)
	return tmp

}
create_vertex_buffers :: proc(model: ^Model, vertices: []Vertex) {
	model.vertex_count = u32(len(vertices))
	assert(model.vertex_count >= 3, "vertex count must be atleast 3")
	buffer_size: vk.DeviceSize = vk.DeviceSize(size_of(vertices[0]) * model.vertex_count)
	create_buffer(
		model.device,
		buffer_size,
		{.VERTEX_BUFFER},
		{.HOST_VISIBLE, .HOST_COHERENT},
		&model.vertex_buffer,
		&model.vertex_buffer_memory,
	)
	data: rawptr
	vk.MapMemory(model.logical_device, model.vertex_buffer_memory, 0, buffer_size, {}, &data)
	intrinsics.mem_copy_non_overlapping(data, raw_data(vertices), buffer_size)
	vk.UnmapMemory(model.logical_device, model.vertex_buffer_memory)
}
// Frees the vertex buffer and its backing memory. Safe to call on a
// zero-valued Model.
model_destroy :: proc(model: ^Model) {
	if model.device == nil {
		return
	}

	vk.DestroyBuffer(model.logical_device, model.vertex_buffer, nil)
	vk.FreeMemory(model.logical_device, model.vertex_buffer_memory, nil)

	model^ = {}
}

model_bind :: proc(model: ^Model, command_buffer: vk.CommandBuffer) {
	buffers: []vk.Buffer = {model.vertex_buffer}
	offsets: []vk.DeviceSize = {0}
	vk.CmdBindVertexBuffers(command_buffer, 0, 1, raw_data(buffers), raw_data(offsets))
}
model_draw :: proc(model: ^Model, command_buffer: vk.CommandBuffer) {
	vk.CmdDraw(command_buffer, model.vertex_count, 1, 0, 0)
}
get_binding_descriptions :: proc() -> [1]vk.VertexInputBindingDescription {
	return {
		{binding = 0, stride = size_of(Vertex), inputRate = .VERTEX},
	}
}
get_attribute_descriptions :: proc() -> [2]vk.VertexInputAttributeDescription {
	return {
		{
			binding = 0,
			location = 0,
			format = .R32G32_SFLOAT,
			offset = u32(offset_of(Vertex, position)),
		},
		{
			binding = 0,
			location = 1,
			format = .R32G32B32_SFLOAT,
			offset = u32(offset_of(Vertex, color)),
		},
	}
}
