#version 330
layout(location=0) in vec4 vertex;
layout(location=1) in vec4 normal;
layout(location=2) in vec2 uv;
uniform mat4 ModelViewProjection;
uniform mat4 transform;
uniform float targetDepth = 0.5;
out vec2 wheelUV;
out vec3 wheelNormal;
void main() {
    // O bloco de 256 px da roda começa em (704,224) na skin de 1024 px.
    wheelUV = (vec2(704.0,224.0) + uv * 256.0) / 1024.0;
    wheelNormal = mat3(transform) * normal.xyz;
    gl_Position = ModelViewProjection * transform * vec4(vertex.xyz,1.0);
    gl_Position.z += 2.0 * (targetDepth - 0.5);
}
