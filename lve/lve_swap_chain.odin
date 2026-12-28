package lve

import "core:fmt"
import vk "vendor:vulkan"

MAX_FRAMES_IN_FLIGHT :: 2

Swap_Chain :: struct {
	using device:               ^Device,
	window_extent:              vk.Extent2D,
	handle:                     vk.SwapchainKHR,
	old_swap_chain:             ^Swap_Chain,
	swap_chain_image_format:    vk.Format,
	swap_chain_extent:          vk.Extent2D,
	swap_chain_images:          [dynamic]vk.Image,
	swap_chain_image_views:     [dynamic]vk.ImageView,
	swap_chain_framebuffers:    [dynamic]vk.Framebuffer,
	render_pass:                vk.RenderPass,
	depth_images:               [dynamic]vk.Image,
	depth_image_memorys:        [dynamic]vk.DeviceMemory,
	depth_image_views:          [dynamic]vk.ImageView,
	image_available_semaphores: [dynamic]vk.Semaphore,
	render_finished_semaphores: [dynamic]vk.Semaphore,
	in_flight_fences:           [dynamic]vk.Fence,
	images_in_flight:           [dynamic]vk.Fence,
	current_frame:              int,
}


swap_chain_init :: proc {
	swap_chain_init_no_previous,
	swap_chain_init_previous,
}
swap_chain_init_previous :: proc(
	device: ^Device,
	window_extent: vk.Extent2D,
	previous: ^Swap_Chain,
) -> Swap_Chain {
	sc := Swap_Chain {
		device        = device,
		window_extent = window_extent,
	}
	sc.old_swap_chain = previous
	create_swap_chain(&sc)
	create_image_views(&sc)
	create_render_pass(&sc)
	create_depth_resources(&sc)
	create_framebuffers(&sc)
	create_sync_objects(&sc)

	// vkCreateSwapchainKHR only retires the old swapchain handle passed via
	// oldSwapchain; the old Swap_Chain's resources are still ours to free.
	swap_chain_destroy(previous)
	sc.old_swap_chain = nil
	return sc
}
// Constructor: builds every swap chain resource and returns the finished value.
swap_chain_init_no_previous :: proc(device: ^Device, window_extent: vk.Extent2D) -> Swap_Chain {
	sc := Swap_Chain {
		device        = device,
		window_extent = window_extent,
	}
	create_swap_chain(&sc)
	create_image_views(&sc)
	create_render_pass(&sc)
	create_depth_resources(&sc)
	create_framebuffers(&sc)
	create_sync_objects(&sc)
	return sc
}

// Destructor: releases everything in the reverse order of creation.
// Safe to call on a zero-valued Swap_Chain (e.g. an already-torn-down one).
swap_chain_destroy :: proc(sc: ^Swap_Chain) {
	if sc.device == nil {
		return
	}
	dev := sc.logical_device

	for image_view in sc.swap_chain_image_views {
		vk.DestroyImageView(dev, image_view, nil)
	}
	delete(sc.swap_chain_image_views)

	if sc.handle != (vk.SwapchainKHR{}) {
		vk.DestroySwapchainKHR(dev, sc.handle, nil)
	}
	delete(sc.swap_chain_images)

	for i in 0 ..< len(sc.depth_images) {
		vk.DestroyImageView(dev, sc.depth_image_views[i], nil)
		vk.DestroyImage(dev, sc.depth_images[i], nil)
		vk.FreeMemory(dev, sc.depth_image_memorys[i], nil)
	}
	delete(sc.depth_images)
	delete(sc.depth_image_memorys)
	delete(sc.depth_image_views)

	for framebuffer in sc.swap_chain_framebuffers {
		vk.DestroyFramebuffer(dev, framebuffer, nil)
	}
	delete(sc.swap_chain_framebuffers)

	vk.DestroyRenderPass(dev, sc.render_pass, nil)

	// cleanup synchronization objects
	for i in 0 ..< MAX_FRAMES_IN_FLIGHT {
		vk.DestroySemaphore(dev, sc.render_finished_semaphores[i], nil)
		vk.DestroySemaphore(dev, sc.image_available_semaphores[i], nil)
		vk.DestroyFence(dev, sc.in_flight_fences[i], nil)
	}
	delete(sc.image_available_semaphores)
	delete(sc.render_finished_semaphores)
	delete(sc.in_flight_fences)
	// images_in_flight holds borrowed fences (aliases of in_flight_fences),
	// not separately created ones, so only its backing slice is freed here.
	delete(sc.images_in_flight)

	sc^ = {}
}

get_swap_chain_support :: proc(device: ^Device) -> Swap_Chain_Support_Details {
	details: Swap_Chain_Support_Details

	vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(
		device.physical_device,
		device.surface,
		&details.capabilities,
	)

	format_count: u32
	vk.GetPhysicalDeviceSurfaceFormatsKHR(
		device.physical_device,
		device.surface,
		&format_count,
		nil,
	)
	if format_count != 0 {
		resize(&details.formats, int(format_count))
		vk.GetPhysicalDeviceSurfaceFormatsKHR(
			device.physical_device,
			device.surface,
			&format_count,
			raw_data(details.formats),
		)
	}

	present_mode_count: u32
	vk.GetPhysicalDeviceSurfacePresentModesKHR(
		device.physical_device,
		device.surface,
		&present_mode_count,
		nil,
	)
	if present_mode_count != 0 {
		resize(&details.present_modes, int(present_mode_count))
		vk.GetPhysicalDeviceSurfacePresentModesKHR(
			device.physical_device,
			device.surface,
			&present_mode_count,
			raw_data(details.present_modes),
		)
	}

	return details
}


get_frame_buffer :: proc(sc: ^Swap_Chain, index: int) -> vk.Framebuffer {
	return sc.swap_chain_framebuffers[index]
}

get_render_pass :: proc(sc: ^Swap_Chain) -> vk.RenderPass {
	return sc.render_pass
}

get_image_view :: proc(sc: ^Swap_Chain, index: int) -> vk.ImageView {
	return sc.swap_chain_image_views[index]
}
get_height :: proc(chain: Swap_Chain) -> u32 {
	return chain.window_extent.height
}
get_width :: proc(chain: Swap_Chain) -> u32 {
	return chain.window_extent.width
}

get_image_count :: proc(sc: ^Swap_Chain) -> int {
	return len(sc.swap_chain_images)
}

get_swap_chain_image_format :: proc(sc: ^Swap_Chain) -> vk.Format {
	return sc.swap_chain_image_format
}

get_swap_chain_extent :: proc(sc: ^Swap_Chain) -> vk.Extent2D {
	return sc.swap_chain_extent
}


extent_aspect_ratio :: proc(sc: ^Swap_Chain) -> f32 {
	return f32(sc.swap_chain_extent.width) / f32(sc.swap_chain_extent.height)
}

find_depth_format :: proc(sc: ^Swap_Chain) -> vk.Format {
	return find_supported_format(
		sc.device,
		[]vk.Format{.D32_SFLOAT, .D32_SFLOAT_S8_UINT, .D24_UNORM_S8_UINT},
		.OPTIMAL,
		{.DEPTH_STENCIL_ATTACHMENT},
	)
}

acquire_next_image :: proc(sc: ^Swap_Chain, image_index: ^u32) -> vk.Result {
	_ = vk.WaitForFences(
		sc.logical_device,
		1,
		raw_data(sc.in_flight_fences[sc.current_frame:]),
		true,
		max(u64),
	)

	result := vk.AcquireNextImageKHR(
		sc.logical_device,
		sc.handle,
		max(u64),
		sc.image_available_semaphores[sc.current_frame], // must be a not signaled semaphore
		{},
		image_index,
	)

	return result
}

submit_command_buffers :: proc(
	sc: ^Swap_Chain,
	buffers: [^]vk.CommandBuffer,
	image_index: ^u32,
) -> vk.Result {
	idx := image_index^

	if sc.images_in_flight[idx] != (vk.Fence{}) {
		_ = vk.WaitForFences(
			sc.logical_device,
			1,
			raw_data(sc.images_in_flight[idx:]),
			true,
			max(u64),
		)
	}
	sc.images_in_flight[idx] = sc.in_flight_fences[sc.current_frame]

	submit_info := vk.SubmitInfo{}
	submit_info.sType = .SUBMIT_INFO

	wait_semaphores := [1]vk.Semaphore{sc.image_available_semaphores[sc.current_frame]}
	wait_stages := [1]vk.PipelineStageFlags{{.COLOR_ATTACHMENT_OUTPUT}}
	submit_info.waitSemaphoreCount = 1
	submit_info.pWaitSemaphores = raw_data(wait_semaphores[:])
	submit_info.pWaitDstStageMask = raw_data(wait_stages[:])

	submit_info.commandBufferCount = 1
	submit_info.pCommandBuffers = &buffers[idx]

	signal_semaphores := [1]vk.Semaphore{sc.render_finished_semaphores[sc.current_frame]}
	submit_info.signalSemaphoreCount = 1
	submit_info.pSignalSemaphores = raw_data(signal_semaphores[:])

	_ = vk.ResetFences(sc.logical_device, 1, raw_data(sc.in_flight_fences[sc.current_frame:]))
	if vk.QueueSubmit(
		   sc.graphics_queue,
		   1,
		   &submit_info,
		   sc.in_flight_fences[sc.current_frame],
	   ) !=
	   .SUCCESS {
		panic("failed to submit draw command buffer!")
	}

	present_info := vk.PresentInfoKHR{}
	present_info.sType = .PRESENT_INFO_KHR

	present_info.waitSemaphoreCount = 1
	present_info.pWaitSemaphores = raw_data(signal_semaphores[:])

	swap_chains := [1]vk.SwapchainKHR{sc.handle}
	present_info.swapchainCount = 1
	present_info.pSwapchains = raw_data(swap_chains[:])

	present_info.pImageIndices = image_index

	result := vk.QueuePresentKHR(sc.present_queue, &present_info)

	sc.current_frame = (sc.current_frame + 1) % MAX_FRAMES_IN_FLIGHT

	return result
}

create_swap_chain :: proc(sc: ^Swap_Chain) {
	swap_chain_support := get_swap_chain_support(sc.device)
	defer destroy_swap_chain_support_details(&swap_chain_support)

	surface_format := choose_swap_surface_format(swap_chain_support.formats[:])
	present_mode := choose_swap_present_mode(swap_chain_support.present_modes[:])
	extent := choose_swap_extent(sc, swap_chain_support.capabilities)

	image_count := swap_chain_support.capabilities.minImageCount + 1
	if swap_chain_support.capabilities.maxImageCount > 0 &&
	   image_count > swap_chain_support.capabilities.maxImageCount {
		image_count = swap_chain_support.capabilities.maxImageCount
	}

	create_info := vk.SwapchainCreateInfoKHR{}
	create_info.sType = .SWAPCHAIN_CREATE_INFO_KHR
	create_info.surface = sc.surface

	create_info.minImageCount = image_count
	create_info.imageFormat = surface_format.format
	create_info.imageColorSpace = surface_format.colorSpace
	create_info.imageExtent = extent
	create_info.imageArrayLayers = 1
	create_info.imageUsage = {.COLOR_ATTACHMENT}

	indices := find_physical_queue_families(sc.device)
	queue_family_indices := [2]u32{indices.graphics_family, indices.present_family}

	if indices.graphics_family != indices.present_family {
		create_info.imageSharingMode = .CONCURRENT
		create_info.queueFamilyIndexCount = 2
		create_info.pQueueFamilyIndices = raw_data(queue_family_indices[:])
	} else {
		create_info.imageSharingMode = .EXCLUSIVE
		create_info.queueFamilyIndexCount = 0 // Optional
		create_info.pQueueFamilyIndices = nil // Optional
	}

	create_info.preTransform = swap_chain_support.capabilities.currentTransform
	create_info.compositeAlpha = {.OPAQUE}

	create_info.presentMode = present_mode
	create_info.clipped = true

	create_info.oldSwapchain = sc.old_swap_chain == nil ? {} : sc.old_swap_chain.handle

	if vk.CreateSwapchainKHR(sc.logical_device, &create_info, nil, &sc.handle) != .SUCCESS {
		panic("failed to create swap chain!")
	}

	// we only specified a minimum number of images in the swap chain, so the implementation is
	// allowed to create a swap chain with more. That's why we'll first query the final number of
	// images, resize the slice, and call it again to retrieve the handles.
	vk.GetSwapchainImagesKHR(sc.logical_device, sc.handle, &image_count, nil)
	resize(&sc.swap_chain_images, int(image_count))
	vk.GetSwapchainImagesKHR(
		sc.logical_device,
		sc.handle,
		&image_count,
		raw_data(sc.swap_chain_images),
	)

	sc.swap_chain_image_format = surface_format.format
	sc.swap_chain_extent = extent
}

create_image_views :: proc(sc: ^Swap_Chain) {
	resize(&sc.swap_chain_image_views, len(sc.swap_chain_images))
	for image, i in sc.swap_chain_images {
		view_info := vk.ImageViewCreateInfo{}
		view_info.sType = .IMAGE_VIEW_CREATE_INFO
		view_info.image = image
		view_info.viewType = .D2
		view_info.format = sc.swap_chain_image_format
		view_info.subresourceRange.aspectMask = {.COLOR}
		view_info.subresourceRange.baseMipLevel = 0
		view_info.subresourceRange.levelCount = 1
		view_info.subresourceRange.baseArrayLayer = 0
		view_info.subresourceRange.layerCount = 1

		if vk.CreateImageView(sc.logical_device, &view_info, nil, &sc.swap_chain_image_views[i]) !=
		   .SUCCESS {
			panic("failed to create texture image view!")
		}
	}
}

create_render_pass :: proc(sc: ^Swap_Chain) {
	depth_attachment := vk.AttachmentDescription{}
	depth_attachment.format = find_depth_format(sc)
	depth_attachment.samples = {._1}
	depth_attachment.loadOp = .CLEAR
	depth_attachment.storeOp = .DONT_CARE
	depth_attachment.stencilLoadOp = .DONT_CARE
	depth_attachment.stencilStoreOp = .DONT_CARE
	depth_attachment.initialLayout = .UNDEFINED
	depth_attachment.finalLayout = .DEPTH_STENCIL_ATTACHMENT_OPTIMAL

	depth_attachment_ref := vk.AttachmentReference{}
	depth_attachment_ref.attachment = 1
	depth_attachment_ref.layout = .DEPTH_STENCIL_ATTACHMENT_OPTIMAL

	color_attachment := vk.AttachmentDescription{}
	color_attachment.format = get_swap_chain_image_format(sc)
	color_attachment.samples = {._1}
	color_attachment.loadOp = .CLEAR
	color_attachment.storeOp = .STORE
	color_attachment.stencilStoreOp = .DONT_CARE
	color_attachment.stencilLoadOp = .DONT_CARE
	color_attachment.initialLayout = .UNDEFINED
	color_attachment.finalLayout = .PRESENT_SRC_KHR

	color_attachment_ref := [1]vk.AttachmentReference{}
	color_attachment_ref[0].attachment = 0
	color_attachment_ref[0].layout = .COLOR_ATTACHMENT_OPTIMAL

	subpass := vk.SubpassDescription{}
	subpass.pipelineBindPoint = .GRAPHICS
	subpass.colorAttachmentCount = 1
	subpass.pColorAttachments = raw_data(color_attachment_ref[:])
	subpass.pDepthStencilAttachment = &depth_attachment_ref

	dependency := vk.SubpassDependency{}
	dependency.srcSubpass = vk.SUBPASS_EXTERNAL
	dependency.srcAccessMask = {}
	dependency.srcStageMask = {.COLOR_ATTACHMENT_OUTPUT, .EARLY_FRAGMENT_TESTS}
	dependency.dstSubpass = 0
	dependency.dstStageMask = {.COLOR_ATTACHMENT_OUTPUT, .EARLY_FRAGMENT_TESTS}
	dependency.dstAccessMask = {.COLOR_ATTACHMENT_WRITE, .DEPTH_STENCIL_ATTACHMENT_WRITE}

	attachments := [2]vk.AttachmentDescription{color_attachment, depth_attachment}
	render_pass_info := vk.RenderPassCreateInfo{}
	render_pass_info.sType = .RENDER_PASS_CREATE_INFO
	render_pass_info.attachmentCount = u32(len(attachments))
	render_pass_info.pAttachments = raw_data(attachments[:])
	render_pass_info.subpassCount = 1
	render_pass_info.pSubpasses = &subpass
	render_pass_info.dependencyCount = 1
	render_pass_info.pDependencies = &dependency

	if vk.CreateRenderPass(sc.logical_device, &render_pass_info, nil, &sc.render_pass) != .SUCCESS {
		panic("failed to create render pass!")
	}
}

create_framebuffers :: proc(sc: ^Swap_Chain) {
	resize(&sc.swap_chain_framebuffers, get_image_count(sc))
	for i in 0 ..< get_image_count(sc) {
		attachments := [2]vk.ImageView{sc.swap_chain_image_views[i], sc.depth_image_views[i]}

		framebuffer_info := vk.FramebufferCreateInfo{}
		framebuffer_info.sType = .FRAMEBUFFER_CREATE_INFO
		framebuffer_info.renderPass = sc.render_pass
		framebuffer_info.attachmentCount = u32(len(attachments))
		framebuffer_info.pAttachments = raw_data(attachments[:])
		framebuffer_info.width = sc.swap_chain_extent.width
		framebuffer_info.height = sc.swap_chain_extent.height
		framebuffer_info.layers = 1

		if vk.CreateFramebuffer(
			   sc.logical_device,
			   &framebuffer_info,
			   nil,
			   &sc.swap_chain_framebuffers[i],
		   ) !=
		   .SUCCESS {
			panic("failed to create framebuffer!")
		}
	}
}

create_depth_resources :: proc(sc: ^Swap_Chain) {
	depth_format := find_depth_format(sc)

	resize(&sc.depth_images, get_image_count(sc))
	resize(&sc.depth_image_memorys, get_image_count(sc))
	resize(&sc.depth_image_views, get_image_count(sc))

	for i in 0 ..< len(sc.depth_images) {
		image_info := vk.ImageCreateInfo{}
		image_info.sType = .IMAGE_CREATE_INFO
		image_info.imageType = .D2
		image_info.extent.width = sc.swap_chain_extent.width
		image_info.extent.height = sc.swap_chain_extent.height
		image_info.extent.depth = 1
		image_info.mipLevels = 1
		image_info.arrayLayers = 1
		image_info.format = depth_format
		image_info.tiling = .OPTIMAL
		image_info.initialLayout = .UNDEFINED
		image_info.usage = {.DEPTH_STENCIL_ATTACHMENT}
		image_info.samples = {._1}
		image_info.sharingMode = .EXCLUSIVE
		image_info.flags = {}

		create_image_with_info(
			sc.device,
			&image_info,
			{.DEVICE_LOCAL},
			&sc.depth_images[i],
			&sc.depth_image_memorys[i],
		)

		view_info := vk.ImageViewCreateInfo{}
		view_info.sType = .IMAGE_VIEW_CREATE_INFO
		view_info.image = sc.depth_images[i]
		view_info.viewType = .D2
		view_info.format = depth_format
		view_info.subresourceRange.aspectMask = {.DEPTH}
		view_info.subresourceRange.baseMipLevel = 0
		view_info.subresourceRange.levelCount = 1
		view_info.subresourceRange.baseArrayLayer = 0
		view_info.subresourceRange.layerCount = 1

		if vk.CreateImageView(sc.logical_device, &view_info, nil, &sc.depth_image_views[i]) !=
		   .SUCCESS {
			panic("failed to create texture image view!")
		}
	}
}

create_sync_objects :: proc(sc: ^Swap_Chain) {
	// resize zero-initializes new elements, so images_in_flight starts as null handles
	resize(&sc.image_available_semaphores, MAX_FRAMES_IN_FLIGHT)
	resize(&sc.render_finished_semaphores, MAX_FRAMES_IN_FLIGHT)
	resize(&sc.in_flight_fences, MAX_FRAMES_IN_FLIGHT)
	resize(&sc.images_in_flight, get_image_count(sc))

	semaphore_info := vk.SemaphoreCreateInfo{}
	semaphore_info.sType = .SEMAPHORE_CREATE_INFO

	fence_info := vk.FenceCreateInfo{}
	fence_info.sType = .FENCE_CREATE_INFO
	fence_info.flags = {.SIGNALED}

	dev := sc.logical_device
	for i in 0 ..< MAX_FRAMES_IN_FLIGHT {
		if vk.CreateSemaphore(dev, &semaphore_info, nil, &sc.image_available_semaphores[i]) !=
			   .SUCCESS ||
		   vk.CreateSemaphore(dev, &semaphore_info, nil, &sc.render_finished_semaphores[i]) !=
			   .SUCCESS ||
		   vk.CreateFence(dev, &fence_info, nil, &sc.in_flight_fences[i]) != .SUCCESS {
			panic("failed to create synchronization objects for a frame!")
		}
	}
}

choose_swap_surface_format :: proc(
	available_formats: []vk.SurfaceFormatKHR,
) -> vk.SurfaceFormatKHR {
	for available_format in available_formats {
		if available_format.format == .B8G8R8A8_SRGB &&
		   available_format.colorSpace == .SRGB_NONLINEAR {
			return available_format
		}
	}

	return available_formats[0]
}

choose_swap_present_mode :: proc(
	available_present_modes: []vk.PresentModeKHR,
) -> vk.PresentModeKHR {
	fmt.println("Present mode: V-Sync")
	return .FIFO
}

choose_swap_extent :: proc(
	sc: ^Swap_Chain,
	capabilities: vk.SurfaceCapabilitiesKHR,
) -> vk.Extent2D {
	if capabilities.currentExtent.width != max(u32) {
		return capabilities.currentExtent
	}

	actual_extent := sc.window_extent
	actual_extent.width = clamp(
		actual_extent.width,
		capabilities.minImageExtent.width,
		capabilities.maxImageExtent.width,
	)
	actual_extent.height = clamp(
		actual_extent.height,
		capabilities.minImageExtent.height,
		capabilities.maxImageExtent.height,
	)

	return actual_extent
}
