package lve

// Translated from my_engine_device.cpp (LittleVulkanEngine).
//
// Assumptions, since the C++ header was not part of the upload:
//   - Window is defined elsewhere (its translation) with a
//     `handle: glfw.WindowHandle` field and a
//     `create_window_surface(window: ^Window, instance: vk.Instance, surface: ^vk.SurfaceKHR)` proc.
//   - The header's members (validation layers, device extensions, the
//     enableValidationLayers flag) are recreated below as package-level values.
//   - Every C++ `throw std::runtime_error(...)` becomes `panic(...)`.

import "base:runtime"
import "core:fmt"
import "vendor:glfw"
import vk "vendor:vulkan"

is_complete :: proc(indices: Queue_Family_Indices) -> bool {
	return indices.graphics_family_has_value && indices.present_family_has_value
}
// ---------------------------------------------------------------------------
// Local callback and extension-proc helpers
// ---------------------------------------------------------------------------

debug_callback :: proc "system" (
	message_severity: vk.DebugUtilsMessageSeverityFlagsEXT,
	message_type: vk.DebugUtilsMessageTypeFlagsEXT,
	p_callback_data: ^vk.DebugUtilsMessengerCallbackDataEXT,
	p_user_data: rawptr,
) -> b32 {
	context = runtime.default_context()
	fmt.eprintln("validation layer:", p_callback_data.pMessage)
	return false
}

create_debug_utils_messenger_ext :: proc(
	instance: vk.Instance,
	p_create_info: ^vk.DebugUtilsMessengerCreateInfoEXT,
	p_allocator: ^vk.AllocationCallbacks,
	p_debug_messenger: ^vk.DebugUtilsMessengerEXT,
) -> vk.Result {
	func := transmute(vk.ProcCreateDebugUtilsMessengerEXT)vk.GetInstanceProcAddr(
		instance,
		"vkCreateDebugUtilsMessengerEXT",
	)
	if func != nil {
		return func(instance, p_create_info, p_allocator, p_debug_messenger)
	}
	return .ERROR_EXTENSION_NOT_PRESENT
}

destroy_debug_utils_messenger_ext :: proc(
	instance: vk.Instance,
	debug_messenger: vk.DebugUtilsMessengerEXT,
	p_allocator: ^vk.AllocationCallbacks,
) {
	func := transmute(vk.ProcDestroyDebugUtilsMessengerEXT)vk.GetInstanceProcAddr(
		instance,
		"vkDestroyDebugUtilsMessengerEXT",
	)
	if func != nil {
		func(instance, debug_messenger, p_allocator)
	}
}

// ---------------------------------------------------------------------------
// Construction / destruction
// ---------------------------------------------------------------------------

device_init :: proc(window: ^Window) -> Device {
	dev: Device
	dev.window = window

	// Load the global Vulkan procs (vkCreateInstance, vkEnumerate*, ...).
	vk.load_proc_addresses_global(auto_cast glfw.GetInstanceProcAddress)

	create_instance(&dev)
	setup_debug_messenger(&dev)
	create_surface(&dev)
	pick_physical_device(&dev)
	create_logical_device(&dev)
	create_command_pool(&dev)

	return dev
}

device_destroy :: proc(dev: ^Device) {
	if dev.logical_device == nil {
		return
	}

	vk.DestroyCommandPool(dev.logical_device, dev.command_pool, nil)
	vk.DestroyDevice(dev.logical_device, nil)

	if ENABLE_VALIDATION_LAYERS {
		destroy_debug_utils_messenger_ext(dev.instance, dev.debug_messenger, nil)
	}

	vk.DestroySurfaceKHR(dev.instance, dev.surface, nil)
	vk.DestroyInstance(dev.instance, nil)

	dev^ = {}
}

// ---------------------------------------------------------------------------
// Member functions
// ---------------------------------------------------------------------------

create_instance :: proc(dev: ^Device) {
	if ENABLE_VALIDATION_LAYERS && !check_validation_layer_support() {
		panic("validation layers requested, but not available!")
	}

	app_info := vk.ApplicationInfo {
		sType              = .APPLICATION_INFO,
		pApplicationName   = "LittleVulkanEngine App",
		applicationVersion = vk.MAKE_VERSION(1, 0, 0),
		pEngineName        = "No Engine",
		engineVersion      = vk.MAKE_VERSION(1, 0, 0),
		apiVersion         = vk.API_VERSION_1_0,
	}

	create_info := vk.InstanceCreateInfo {
		sType            = .INSTANCE_CREATE_INFO,
		pApplicationInfo = &app_info,
	}

	extensions := get_required_extensions()
	defer delete(extensions)
	create_info.enabledExtensionCount = u32(len(extensions))
	create_info.ppEnabledExtensionNames = raw_data(extensions)

	debug_create_info: vk.DebugUtilsMessengerCreateInfoEXT
	if ENABLE_VALIDATION_LAYERS {
		create_info.enabledLayerCount = u32(len(validation_layers))
		create_info.ppEnabledLayerNames = raw_data(validation_layers)

		populate_debug_messenger_create_info(&debug_create_info)
		create_info.pNext = &debug_create_info
	} else {
		create_info.enabledLayerCount = 0
		create_info.pNext = nil
	}

	if vk.CreateInstance(&create_info, nil, &dev.instance) != .SUCCESS {
		panic("failed to create instance!")
	}

	// Load instance-level procs (surface, debug utils, ...).
	vk.load_proc_addresses_instance(dev.instance)

	has_glfw_required_instance_extensions()
}

pick_physical_device :: proc(dev: ^Device) {
	device_count: u32
	vk.EnumeratePhysicalDevices(dev.instance, &device_count, nil)
	if device_count == 0 {
		panic("failed to find GPUs with Vulkan support!")
	}
	fmt.println("Device count:", device_count)

	devices := make([]vk.PhysicalDevice, int(device_count))
	defer delete(devices)
	vk.EnumeratePhysicalDevices(dev.instance, &device_count, raw_data(devices))

	for device in devices {
		if is_device_suitable(dev, device) {
			dev.physical_device = device
			break
		}
	}

	if dev.physical_device == nil {
		panic("failed to find a suitable GPU!")
	}

	vk.GetPhysicalDeviceProperties(dev.physical_device, &dev.properties)
	fmt.println("physical device:", cstring(&dev.properties.deviceName[0]))
}

create_logical_device :: proc(dev: ^Device) {
	indices := find_queue_families(dev, dev.physical_device)

	queue_create_infos := make([dynamic]vk.DeviceQueueCreateInfo)
	defer delete(queue_create_infos)

	unique_queue_families := make(map[u32]struct{})
	defer delete(unique_queue_families)
	unique_queue_families[indices.graphics_family] = {}
	unique_queue_families[indices.present_family] = {}

	queue_priority: f32 = 1.0
	for queue_family in unique_queue_families {
		append(
			&queue_create_infos,
			vk.DeviceQueueCreateInfo {
				sType            = .DEVICE_QUEUE_CREATE_INFO,
				queueFamilyIndex = queue_family,
				queueCount       = 1,
				pQueuePriorities = &queue_priority,
			},
		)
	}

	device_features := vk.PhysicalDeviceFeatures {
		samplerAnisotropy = true,
	}

	create_info := vk.DeviceCreateInfo {
		sType                   = .DEVICE_CREATE_INFO,
		queueCreateInfoCount    = u32(len(queue_create_infos)),
		pQueueCreateInfos       = raw_data(queue_create_infos),
		pEnabledFeatures        = &device_features,
		enabledExtensionCount   = u32(len(device_extensions)),
		ppEnabledExtensionNames = raw_data(device_extensions),
	}

	// Device-specific validation layers are deprecated, so this may not be
	// strictly necessary, but it mirrors the C++ code.
	if ENABLE_VALIDATION_LAYERS {
		create_info.enabledLayerCount = u32(len(validation_layers))
		create_info.ppEnabledLayerNames = raw_data(validation_layers)
	} else {
		create_info.enabledLayerCount = 0
	}

	if vk.CreateDevice(dev.physical_device, &create_info, nil, &dev.logical_device) != .SUCCESS {
		panic("failed to create logical device!")
	}

	// Load device-level procs.
	vk.load_proc_addresses_device(dev.logical_device)

	vk.GetDeviceQueue(dev.logical_device, indices.graphics_family, 0, &dev.graphics_queue)
	vk.GetDeviceQueue(dev.logical_device, indices.present_family, 0, &dev.present_queue)
}

create_command_pool :: proc(dev: ^Device) {
	queue_family_indices := find_physical_queue_families(dev)

	pool_info := vk.CommandPoolCreateInfo {
		sType            = .COMMAND_POOL_CREATE_INFO,
		queueFamilyIndex = queue_family_indices.graphics_family,
		flags            = {.TRANSIENT, .RESET_COMMAND_BUFFER},
	}

	if vk.CreateCommandPool(dev.logical_device, &pool_info, nil, &dev.command_pool) != .SUCCESS {
		panic("failed to create command pool!")
	}
}

create_surface :: proc(dev: ^Device) {
	create_window_surface(dev.window, dev.instance, &dev.surface)
}

is_device_suitable :: proc(dev: ^Device, device: vk.PhysicalDevice) -> bool {
	indices := find_queue_families(dev, device)

	extensions_supported := check_device_extension_support(dev, device)

	swap_chain_adequate := false
	if extensions_supported {
		swap_chain_support := query_swap_chain_support(dev, device)
		defer destroy_swap_chain_support_details(&swap_chain_support)
		swap_chain_adequate =
			len(swap_chain_support.formats) != 0 && len(swap_chain_support.present_modes) != 0
	}

	supported_features: vk.PhysicalDeviceFeatures
	vk.GetPhysicalDeviceFeatures(device, &supported_features)

	return(
		is_complete(indices) &&
		extensions_supported &&
		swap_chain_adequate &&
		bool(supported_features.samplerAnisotropy) \
	)
}

populate_debug_messenger_create_info :: proc(
	create_info: ^vk.DebugUtilsMessengerCreateInfoEXT,
) {
	create_info^ = {}
	create_info.sType = .DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT
	create_info.messageSeverity = {.WARNING, .ERROR}
	create_info.messageType = {.GENERAL, .VALIDATION, .PERFORMANCE}
	create_info.pfnUserCallback = debug_callback
	create_info.pUserData = nil // Optional
}

setup_debug_messenger :: proc(dev: ^Device) {
	if !ENABLE_VALIDATION_LAYERS {
		return
	}

	create_info: vk.DebugUtilsMessengerCreateInfoEXT
	populate_debug_messenger_create_info(&create_info)

	if create_debug_utils_messenger_ext(dev.instance, &create_info, nil, &dev.debug_messenger) !=
	   .SUCCESS {
		panic("failed to set up debug messenger!")
	}
}

check_validation_layer_support :: proc() -> bool {
	layer_count: u32
	vk.EnumerateInstanceLayerProperties(&layer_count, nil)

	available_layers := make([]vk.LayerProperties, int(layer_count))
	defer delete(available_layers)
	vk.EnumerateInstanceLayerProperties(&layer_count, raw_data(available_layers))

	for layer_name in validation_layers {
		layer_found := false

		for &layer_properties in available_layers {
			if string(layer_name) == string(cstring(&layer_properties.layerName[0])) {
				layer_found = true
				break
			}
		}

		if !layer_found {
			return false
		}
	}

	return true
}

// Caller owns the returned dynamic array and must delete it.
get_required_extensions :: proc() -> [dynamic]cstring {
	glfw_extensions := glfw.GetRequiredInstanceExtensions()

	extensions := make([dynamic]cstring)
	append(&extensions, ..glfw_extensions)

	if ENABLE_VALIDATION_LAYERS {
		append(&extensions, cstring("VK_EXT_debug_utils"))
	}

	return extensions
}

// Name kept from the C++ source (sic).
has_glfw_required_instance_extensions :: proc() {
	extension_count: u32
	vk.EnumerateInstanceExtensionProperties(nil, &extension_count, nil)

	extensions := make([]vk.ExtensionProperties, int(extension_count))
	defer delete(extensions)
	vk.EnumerateInstanceExtensionProperties(nil, &extension_count, raw_data(extensions))

	fmt.println("available extensions:")
	available := make(map[string]struct{})
	defer delete(available)
	for &extension in extensions {
		name := string(cstring(&extension.extensionName[0]))
		fmt.println("\t", name)
		available[name] = {}
	}

	fmt.println("required extensions:")
	required := get_required_extensions()
	defer delete(required)
	for required_ext in required {
		name := string(required_ext)
		fmt.println("\t", name)
		if name not_in available {
			panic("Missing required glfw extension")
		}
	}
}

check_device_extension_support :: proc(dev: ^Device, device: vk.PhysicalDevice) -> bool {
	extension_count: u32
	vk.EnumerateDeviceExtensionProperties(device, nil, &extension_count, nil)

	available_extensions := make([]vk.ExtensionProperties, int(extension_count))
	defer delete(available_extensions)
	vk.EnumerateDeviceExtensionProperties(
		device,
		nil,
		&extension_count,
		raw_data(available_extensions),
	)

	required_extensions := make(map[string]struct{})
	defer delete(required_extensions)
	for ext in device_extensions {
		required_extensions[string(ext)] = {}
	}

	for &extension in available_extensions {
		delete_key(&required_extensions, string(cstring(&extension.extensionName[0])))
	}

	return len(required_extensions) == 0
}

find_queue_families :: proc(dev: ^Device, device: vk.PhysicalDevice) -> Queue_Family_Indices {
	indices: Queue_Family_Indices

	queue_family_count: u32
	vk.GetPhysicalDeviceQueueFamilyProperties(device, &queue_family_count, nil)

	queue_families := make([]vk.QueueFamilyProperties, int(queue_family_count))
	defer delete(queue_families)
	vk.GetPhysicalDeviceQueueFamilyProperties(device, &queue_family_count, raw_data(queue_families))

	for queue_family, i in queue_families {
		idx := u32(i)

		if queue_family.queueCount > 0 && .GRAPHICS in queue_family.queueFlags {
			indices.graphics_family = idx
			indices.graphics_family_has_value = true
		}

		present_support: b32
		vk.GetPhysicalDeviceSurfaceSupportKHR(device, idx, dev.surface, &present_support)
		if queue_family.queueCount > 0 && bool(present_support) {
			indices.present_family = idx
			indices.present_family_has_value = true
		}

		if is_complete(indices) {
			break
		}
	}

	return indices
}

find_physical_queue_families :: proc(dev: ^Device) -> Queue_Family_Indices {
	return find_queue_families(dev, dev.physical_device)
}

// Caller owns the dynamic arrays in the returned details and must delete them
// (see destroy_swap_chain_support_details).
query_swap_chain_support :: proc(
	dev: ^Device,
	device: vk.PhysicalDevice,
) -> Swap_Chain_Support_Details {
	details: Swap_Chain_Support_Details
	vk.GetPhysicalDeviceSurfaceCapabilitiesKHR(device, dev.surface, &details.capabilities)

	format_count: u32
	vk.GetPhysicalDeviceSurfaceFormatsKHR(device, dev.surface, &format_count, nil)

	if format_count != 0 {
		resize(&details.formats, int(format_count))
		vk.GetPhysicalDeviceSurfaceFormatsKHR(
			device,
			dev.surface,
			&format_count,
			raw_data(details.formats),
		)
	}

	present_mode_count: u32
	vk.GetPhysicalDeviceSurfacePresentModesKHR(device, dev.surface, &present_mode_count, nil)

	if present_mode_count != 0 {
		resize(&details.present_modes, int(present_mode_count))
		vk.GetPhysicalDeviceSurfacePresentModesKHR(
			device,
			dev.surface,
			&present_mode_count,
			raw_data(details.present_modes),
		)
	}

	return details
}

find_supported_format :: proc(
	dev: ^Device,
	candidates: []vk.Format,
	tiling: vk.ImageTiling,
	features: vk.FormatFeatureFlags,
) -> vk.Format {
	for format in candidates {
		props: vk.FormatProperties
		vk.GetPhysicalDeviceFormatProperties(dev.physical_device, format, &props)

		if tiling == .LINEAR && (props.linearTilingFeatures & features) == features {
			return format
		} else if tiling == .OPTIMAL && (props.optimalTilingFeatures & features) == features {
			return format
		}
	}

	panic("failed to find supported format!")
}

find_memory_type :: proc(
	dev: ^Device,
	type_filter: u32,
	properties: vk.MemoryPropertyFlags,
) -> u32 {
	mem_properties: vk.PhysicalDeviceMemoryProperties
	vk.GetPhysicalDeviceMemoryProperties(dev.physical_device, &mem_properties)

	for i in 0 ..< mem_properties.memoryTypeCount {
		if (type_filter & (1 << i)) != 0 &&
		   (mem_properties.memoryTypes[i].propertyFlags & properties) == properties {
			return i
		}
	}

	panic("failed to find suitable memory type!")
}

create_buffer :: proc(
	dev: ^Device,
	size: vk.DeviceSize,
	usage: vk.BufferUsageFlags,
	properties: vk.MemoryPropertyFlags,
	buffer: ^vk.Buffer,
	buffer_memory: ^vk.DeviceMemory,
) {
	buffer_info := vk.BufferCreateInfo {
		sType       = .BUFFER_CREATE_INFO,
		size        = size,
		usage       = usage,
		sharingMode = .EXCLUSIVE,
	}

	if vk.CreateBuffer(dev.logical_device, &buffer_info, nil, buffer) != .SUCCESS {
		panic("failed to create vertex buffer!")
	}

	mem_requirements: vk.MemoryRequirements
	vk.GetBufferMemoryRequirements(dev.logical_device, buffer^, &mem_requirements)

	alloc_info := vk.MemoryAllocateInfo {
		sType           = .MEMORY_ALLOCATE_INFO,
		allocationSize  = mem_requirements.size,
		memoryTypeIndex = find_memory_type(dev, mem_requirements.memoryTypeBits, properties),
	}

	if vk.AllocateMemory(dev.logical_device, &alloc_info, nil, buffer_memory) != .SUCCESS {
		panic("failed to allocate vertex buffer memory!")
	}

	vk.BindBufferMemory(dev.logical_device, buffer^, buffer_memory^, 0)
}

begin_single_time_commands :: proc(dev: ^Device) -> vk.CommandBuffer {
	alloc_info := vk.CommandBufferAllocateInfo {
		sType              = .COMMAND_BUFFER_ALLOCATE_INFO,
		level              = .PRIMARY,
		commandPool        = dev.command_pool,
		commandBufferCount = 1,
	}

	command_buffer: vk.CommandBuffer
	vk.AllocateCommandBuffers(dev.logical_device, &alloc_info, &command_buffer)

	begin_info := vk.CommandBufferBeginInfo {
		sType = .COMMAND_BUFFER_BEGIN_INFO,
		flags = {.ONE_TIME_SUBMIT},
	}

	vk.BeginCommandBuffer(command_buffer, &begin_info)
	return command_buffer
}

end_single_time_commands :: proc(dev: ^Device, command_buffer: vk.CommandBuffer) {
	vk.EndCommandBuffer(command_buffer)

	cb := command_buffer
	submit_info := vk.SubmitInfo {
		sType              = .SUBMIT_INFO,
		commandBufferCount = 1,
		pCommandBuffers    = &cb,
	}

	vk.QueueSubmit(dev.graphics_queue, 1, &submit_info, vk.Fence(0))
	vk.QueueWaitIdle(dev.graphics_queue)

	vk.FreeCommandBuffers(dev.logical_device, dev.command_pool, 1, &cb)
}

copy_buffer :: proc(dev: ^Device, src_buffer: vk.Buffer, dst_buffer: vk.Buffer, size: vk.DeviceSize) {
	command_buffer := begin_single_time_commands(dev)

	copy_region := vk.BufferCopy {
		srcOffset = 0, // Optional
		dstOffset = 0, // Optional
		size      = size,
	}
	vk.CmdCopyBuffer(command_buffer, src_buffer, dst_buffer, 1, &copy_region)

	end_single_time_commands(dev, command_buffer)
}

copy_buffer_to_image :: proc(
	dev: ^Device,
	buffer: vk.Buffer,
	image: vk.Image,
	width: u32,
	height: u32,
	layer_count: u32,
) {
	command_buffer := begin_single_time_commands(dev)

	region := vk.BufferImageCopy{}
	region.bufferOffset = 0
	region.bufferRowLength = 0
	region.bufferImageHeight = 0

	region.imageSubresource.aspectMask = {.COLOR}
	region.imageSubresource.mipLevel = 0
	region.imageSubresource.baseArrayLayer = 0
	region.imageSubresource.layerCount = layer_count

	region.imageOffset = {0, 0, 0}
	region.imageExtent = {width = width, height = height, depth = 1}

	vk.CmdCopyBufferToImage(command_buffer, buffer, image, .TRANSFER_DST_OPTIMAL, 1, &region)
	end_single_time_commands(dev, command_buffer)
}

create_image_with_info :: proc(
	dev: ^Device,
	image_info: ^vk.ImageCreateInfo,
	properties: vk.MemoryPropertyFlags,
	image: ^vk.Image,
	image_memory: ^vk.DeviceMemory,
) {
	if vk.CreateImage(dev.logical_device, image_info, nil, image) != .SUCCESS {
		panic("failed to create image!")
	}

	mem_requirements: vk.MemoryRequirements
	vk.GetImageMemoryRequirements(dev.logical_device, image^, &mem_requirements)

	alloc_info := vk.MemoryAllocateInfo {
		sType           = .MEMORY_ALLOCATE_INFO,
		allocationSize  = mem_requirements.size,
		memoryTypeIndex = find_memory_type(dev, mem_requirements.memoryTypeBits, properties),
	}

	if vk.AllocateMemory(dev.logical_device, &alloc_info, nil, image_memory) != .SUCCESS {
		panic("failed to allocate image memory!")
	}

	if vk.BindImageMemory(dev.logical_device, image^, image_memory^, 0) != .SUCCESS {
		panic("failed to bind image memory!")
	}
}
