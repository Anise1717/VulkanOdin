#version 450
layout(location = 0) out vec4 out_Color;
layout(push_constant) uniform Push{
	vec2 offset;
	vec3 color;
}push;
void main() {
        out_Color = vec4(push.color, 1.0);
}
