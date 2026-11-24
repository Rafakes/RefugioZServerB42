#version 330
// RZ original shader: static vehicle mesh layout, independent headlamp cover.
layout(location=0) in vec4 vertex;
layout(location=1) in vec4 normal;
layout(location=2) in vec2 uv;
uniform mat4 ModelViewProjection;
uniform mat4 transform;
uniform float targetDepth = 0.5;
out vec3 lensNormal;
out vec2 lensUV;
void main() {
    lensNormal = mat3(transform) * normal.xyz;
    lensUV = uv;
    gl_Position = ModelViewProjection * transform * vec4(vertex.xyz, 1.0);
    gl_Position.z += 2.0 * (targetDepth - 0.5);
}
