package lve
import "core:fmt"
import "core:os"

import vk "vendor:vulkan"

Pipeline_Config_Info :: struct {
	viewport_info:          vk.PipelineViewportStateCreateInfo,
	input_assembly_info:    vk.PipelineInputAssemblyStateCreateInfo,
	rasterization_info:     vk.PipelineRasterizationStateCreateInfo,
	multisample_info:       vk.PipelineMultisampleStateCreateInfo,
	color_blend_attachment: vk.PipelineColorBlendAttachmentState,
	color_blend_info:       vk.PipelineColorBlendStateCreateInfo,
	depth_stencil_info:     vk.PipelineDepthStencilStateCreateInfo,
	dynamic_state_enables:  [2]vk.DynamicState,
	dynamic_state_info:     vk.PipelineDynamicStateCreateInfo,
	pipeline_layout:        vk.PipelineLayout,
	render_pass:            vk.RenderPass,
	subpass:                u32,
}
Pipeline :: struct {
	using device:       ^Device,
	graphics_pipeline:  vk.Pipeline,
	pipeline_config:    Pipeline_Config_Info,
	vert_shader_module: vk.ShaderModule,
	frag_shader_module: vk.ShaderModule,
}
pipeline_read_file :: proc(filepath: string) -> ([]byte, bool) {
	data, ok := os.read_entire_file(filepath, context.allocator)
	if ok != nil {
		fmt.eprintfln("failed to open file: %s", filepath)
		return nil, false
	}
	return data, true
}
pipeline_init :: proc(
	device: ^Device,
	vert_path: string,
	frag_path: string,
	config_info: ^Pipeline_Config_Info,
) -> Pipeline {
	vert_code, _ := pipeline_read_file(vert_path)
	frag_code, _ := pipeline_read_file(frag_path)
	assert(config_info.pipeline_layout != {}, "no pipeline layout set")
	assert(config_info.render_pass != {}, "no pipeline layout set")
	config_info.viewport_info.pViewports = nil
	config_info.viewport_info.pScissors = nil
	config_info.color_blend_info.pAttachments = &config_info.color_blend_attachment
	tmp := Pipeline {
		device          = device,
		pipeline_config = config_info^,
	}
	create_shader_module(&tmp, vert_code, &tmp.vert_shader_module)
	create_shader_module(&tmp, frag_code, &tmp.frag_shader_module)
	shader_stages: [2]vk.PipelineShaderStageCreateInfo
	shader_stages[0].sType = .PIPELINE_SHADER_STAGE_CREATE_INFO
	shader_stages[0].stage = {.VERTEX}
	shader_stages[0].module = tmp.vert_shader_module
	shader_stages[0].pName = "main"
	shader_stages[0].flags = {}
	shader_stages[0].pNext = nil
	shader_stages[0].pSpecializationInfo = nil

	shader_stages[1].sType = .PIPELINE_SHADER_STAGE_CREATE_INFO
	shader_stages[1].stage = {.FRAGMENT}
	shader_stages[1].module = tmp.frag_shader_module
	shader_stages[1].pName = "main"
	shader_stages[1].flags = {}
	shader_stages[1].pNext = nil
	shader_stages[1].pSpecializationInfo = nil

	binding_description := get_binding_descriptions()
	attribute_descriptions := get_attribute_descriptions()
	vertex_input_info: vk.PipelineVertexInputStateCreateInfo
	vertex_input_info.sType = .PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO
	vertex_input_info.vertexAttributeDescriptionCount = u32(len(attribute_descriptions))
	vertex_input_info.vertexBindingDescriptionCount = u32(len(binding_description))
	vertex_input_info.pVertexAttributeDescriptions = raw_data(attribute_descriptions[:])
	vertex_input_info.pVertexBindingDescriptions = raw_data(binding_description[:])

	m_shader_stages: [^]vk.PipelineShaderStageCreateInfo = raw_data(&shader_stages)
	pipeline_info: vk.GraphicsPipelineCreateInfo
	pipeline_info.sType = .GRAPHICS_PIPELINE_CREATE_INFO
	pipeline_info.stageCount = 2
	pipeline_info.pStages = m_shader_stages
	pipeline_info.pVertexInputState = &vertex_input_info
	pipeline_info.pInputAssemblyState = &config_info.input_assembly_info
	pipeline_info.pViewportState = &config_info.viewport_info
	pipeline_info.pRasterizationState = &config_info.rasterization_info
	pipeline_info.pMultisampleState = &config_info.multisample_info
	pipeline_info.pDepthStencilState = &config_info.depth_stencil_info
	pipeline_info.pColorBlendState = &config_info.color_blend_info
	pipeline_info.pDynamicState = &config_info.dynamic_state_info

	pipeline_info.layout = config_info.pipeline_layout
	pipeline_info.renderPass = config_info.render_pass
	pipeline_info.subpass = config_info.subpass
	pipeline_info.basePipelineHandle = vk.Pipeline{}
	pipeline_info.basePipelineIndex = -1
	if vk.CreateGraphicsPipelines(
		   device.logical_device,
		   {},
		   1,
		   &pipeline_info,
		   nil,
		   &tmp.graphics_pipeline,
	   ) !=
	   .SUCCESS {
		panic("failed to create graphics pipeline")
	}
	return tmp
}
pipeline_bind :: proc(pipeline: ^Pipeline, command_buffer: vk.CommandBuffer) {
	vk.CmdBindPipeline(command_buffer, .GRAPHICS, pipeline.graphics_pipeline)
}

// Frees the shader modules (only needed transiently to build the pipeline)
// and the pipeline itself. Safe to call on a zero-valued Pipeline.
pipeline_destroy :: proc(pipeline: ^Pipeline) {
	if pipeline.device == nil {
		return
	}

	device := pipeline.logical_device
	vk.DestroyShaderModule(device, pipeline.vert_shader_module, nil)
	vk.DestroyShaderModule(device, pipeline.frag_shader_module, nil)
	vk.DestroyPipeline(device, pipeline.graphics_pipeline, nil)

	pipeline^ = {}
}

create_shader_module :: proc(
	pipeline: ^Pipeline,
	shader_code: []byte,
	shader_module: ^vk.ShaderModule,
) {
	create_info := vk.ShaderModuleCreateInfo{}
	create_info.sType = .SHADER_MODULE_CREATE_INFO
	create_info.codeSize = len(shader_code)
	create_info.pCode = cast(^u32)raw_data(shader_code)
	if vk.CreateShaderModule(pipeline.logical_device, &create_info, nil, shader_module) !=
	   .SUCCESS {
		panic("failed to create shader module")
	}
}

default_pipeline_config :: proc(config_info: ^Pipeline_Config_Info) {
	config_info.input_assembly_info.sType = .PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO

	config_info.input_assembly_info.topology = .TRIANGLE_LIST
	config_info.input_assembly_info.primitiveRestartEnable = false

	config_info.viewport_info.sType = .PIPELINE_VIEWPORT_STATE_CREATE_INFO
	config_info.viewport_info.viewportCount = 1
	config_info.viewport_info.scissorCount = 1

	config_info.rasterization_info.sType = .PIPELINE_RASTERIZATION_STATE_CREATE_INFO
	config_info.rasterization_info.depthBiasEnable = false
	config_info.rasterization_info.rasterizerDiscardEnable = false
	config_info.rasterization_info.polygonMode = .FILL
	config_info.rasterization_info.lineWidth = 1.0
	config_info.rasterization_info.cullMode = vk.CullModeFlags_NONE
	config_info.rasterization_info.frontFace = .CLOCKWISE
	config_info.rasterization_info.depthBiasEnable = false
	config_info.rasterization_info.depthBiasConstantFactor = 0.0
	config_info.rasterization_info.depthBiasClamp = 0.0
	config_info.rasterization_info.depthBiasSlopeFactor = 0.0

	config_info.multisample_info.sType = .PIPELINE_MULTISAMPLE_STATE_CREATE_INFO
	config_info.multisample_info.sampleShadingEnable = false
	config_info.multisample_info.rasterizationSamples = {._1}
	config_info.multisample_info.minSampleShading = 1.0
	config_info.multisample_info.pSampleMask = nil
	config_info.multisample_info.alphaToCoverageEnable = false
	config_info.multisample_info.alphaToOneEnable = false

	config_info.color_blend_attachment.colorWriteMask = {.R, .G, .B, .A}
	config_info.color_blend_attachment.blendEnable = false
	config_info.color_blend_attachment.srcColorBlendFactor = .ONE
	config_info.color_blend_attachment.dstColorBlendFactor = .ZERO
	config_info.color_blend_attachment.colorBlendOp = .ADD
	config_info.color_blend_attachment.srcAlphaBlendFactor = .ONE
	config_info.color_blend_attachment.dstAlphaBlendFactor = .ZERO
	config_info.color_blend_attachment.alphaBlendOp = .ADD

	config_info.color_blend_info.sType = .PIPELINE_COLOR_BLEND_STATE_CREATE_INFO
	config_info.color_blend_info.logicOpEnable = false
	config_info.color_blend_info.logicOp = .COPY
	config_info.color_blend_info.attachmentCount = 1
	config_info.color_blend_info.blendConstants = {0.0, 0.0, 0.0, 0.0}

	config_info.depth_stencil_info.sType = .PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO
	config_info.depth_stencil_info.depthTestEnable = true
	config_info.depth_stencil_info.depthWriteEnable = true
	config_info.depth_stencil_info.depthCompareOp = .LESS
	config_info.depth_stencil_info.depthBoundsTestEnable = false
	config_info.depth_stencil_info.minDepthBounds = 0.0
	config_info.depth_stencil_info.maxDepthBounds = 1.0
	config_info.depth_stencil_info.stencilTestEnable = false
	config_info.depth_stencil_info.front = {}
	config_info.depth_stencil_info.back = {}

	config_info.dynamic_state_enables = {.VIEWPORT, .SCISSOR}
	config_info.dynamic_state_info.sType = .PIPELINE_DYNAMIC_STATE_CREATE_INFO
	config_info.dynamic_state_info.pDynamicStates = raw_data(config_info.dynamic_state_enables[:])
	config_info.dynamic_state_info.dynamicStateCount = u32(len(config_info.dynamic_state_enables))
	config_info.dynamic_state_info.flags = {}
}
