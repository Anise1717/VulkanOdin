package lve

import "core:c"
import "core:fmt"
import "core:strings"
import "vendor:glfw"
import vk "vendor:vulkan"

Window :: struct {
	handle:               glfw.WindowHandle,
	width:                int,
	height:               int,
	name:                 string,
	frame_buffer_resized: bool,
}

// Does not register the GLFW user pointer: the returned Window is a value
// about to be copied into its caller's final storage, so wiring up the
// resize callback here would leave GLFW pointing at a dead stack slot.
// Callers must call glfw.SetWindowUserPointer once the Window is at its
// permanent address (see first_app_init).
window_init :: proc(w: int, h: int, name: string) -> Window {
	window := Window {
		width  = w,
		height = h,
		name   = name,
	}

	glfw.Init()
	glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API)
	glfw.WindowHint(glfw.RESIZABLE, glfw.TRUE)
	window.handle = glfw.CreateWindow(
		i32(window.width),
		i32(window.height),
		strings.clone_to_cstring(window.name, context.temp_allocator),
		nil,
		nil,
	)
	glfw.SetFramebufferSizeCallback(window.handle, frame_buffer_resized_callback)

	return window
}

window_destroy :: proc(window: ^Window) {
	glfw.DestroyWindow(window.handle)
	glfw.Terminate()
	window^ = {}
}

get_extent :: proc(window: Window) -> vk.Extent2D {
	return {u32(window.width), u32(window.height)}
}

create_window_surface :: proc(window: ^Window, instance: vk.Instance, surface: ^vk.SurfaceKHR) {
	if glfw.CreateWindowSurface(instance, window.handle, nil, surface) != .SUCCESS {
		fmt.eprintln("failed to create surface")
	}
}

frame_buffer_resized_callback :: proc "c" (window: glfw.WindowHandle, width: c.int, height: c.int) {
	win := cast(^Window)glfw.GetWindowUserPointer(window)
	win.frame_buffer_resized = true
	win.width = int(width)
	win.height = int(height)
}
