package lve

// Translated from my_engine_device.hpp (LittleVulkanEngine).
// Only the declarations are translated here: the struct definitions and the
// header-level constants. Function definitions (the inline accessors and the
// out-of-line member functions) live in my_engine_device.odin.
//
// Notes:
//   - C++ `public:` / `private:` sections have no Odin equivalent. Odin only
//     controls visibility at package level, so everything here is visible in
//     package lve.
//   - The deleted copy/move constructors and assignment operators have no
//     Odin equivalent. Odin structs are copied by value.
//   - The header's `const` members are package-level values here.
//   - The C++ `enableValidationLayers` member becomes a compile-time constant.
//     ODIN_DEBUG plays the role of "not NDEBUG".

import vk "vendor:vulkan"

ENABLE_VALIDATION_LAYERS :: ODIN_DEBUG

validation_layers := []cstring{"VK_LAYER_KHRONOS_validation"}
device_extensions := []cstring{vk.KHR_SWAPCHAIN_EXTENSION_NAME}

Swap_Chain_Support_Details :: struct {
	capabilities:  vk.SurfaceCapabilitiesKHR,
	formats:       [dynamic]vk.SurfaceFormatKHR,
	present_modes: [dynamic]vk.PresentModeKHR,
}

// query_swap_chain_support / get_swap_chain_support both heap-allocate
// formats and present_modes; callers must run this once done with them.
destroy_swap_chain_support_details :: proc(details: ^Swap_Chain_Support_Details) {
	delete(details.formats)
	delete(details.present_modes)
}

Queue_Family_Indices :: struct {
	graphics_family:           u32,
	present_family:            u32,
	graphics_family_has_value: bool,
	present_family_has_value:  bool,
}

Device :: struct {
	window:          ^Window,
	instance:        vk.Instance,
	debug_messenger: vk.DebugUtilsMessengerEXT,
	surface:         vk.SurfaceKHR,
	physical_device: vk.PhysicalDevice,
	properties:      vk.PhysicalDeviceProperties,
	logical_device:  vk.Device,
	graphics_queue:  vk.Queue,
	present_queue:   vk.Queue,
	command_pool:    vk.CommandPool,
}
