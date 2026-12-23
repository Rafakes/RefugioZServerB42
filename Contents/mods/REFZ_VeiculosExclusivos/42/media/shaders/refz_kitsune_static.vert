#version 330
layout(location=0) in vec4 vertex;
layout(location=1) in vec4 normal;
uniform mat4 transform;
layout(location=2) in vec2 uv;
layout(location=3) in vec2 uv2;
uniform mat4 ModelViewProjection;
uniform float targetDepth = 0.5;
out vec2 baseUV, texCoords1;
out vec3 surface, eye;
out vec3 localPos;
void main() {
    localPos = vertex.xyz;

    baseUV = uv;
    texCoords1 = uv2;
    surface = mat3(transform)*normal.xyz;
    gl_Position = ModelViewProjection*transform*vec4(vertex.xyz,1.0);
    eye = gl_Position.xyz + vec3(0.2,-0.2,-0.2);
    gl_Position.z += 2.0*(targetDepth-0.5);
}
