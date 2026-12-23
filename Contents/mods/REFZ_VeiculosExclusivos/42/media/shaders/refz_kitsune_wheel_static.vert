#version 330
// RZVehicles B42. Pinças e rodas compartilham o mesmo centro físico.
// U normal: roda, disco e pneu. U >= 8: pinça, com coordenadas em unidades FBX.
// BaseVehicle aplica translação da suspensão, esterço em Y e giro em X,
// nessa ordem. A primeira coluna permanece paralela ao eixo após o giro.
layout(location=0) in vec4 vertex;
layout(location=1) in vec4 normal;
layout(location=2) in vec2 uv;
uniform mat4 ModelViewProjection;
uniform mat4 transform;
uniform float targetDepth = 0.5;
out vec2 wheelUV;
out vec3 rimPosition;
out vec3 wheelNormal;
flat out int finish;
void main() {
    wheelUV = uv;
    rimPosition = vertex.xyz;
    finish = -1;
    vec4 p = transform * vec4(vertex.xyz,1.0);
    wheelNormal = mat3(transform) * normal.xyz;
    if (uv.x >= 8.0) {
        float band = floor(uv.x/16.0+0.5);
        finish = int(band)-1;
        vec2 offset = vec2(uv.x-band*16.0,abs(uv.y-0.5)-16.0);
        vec3 axle = transform[0].xyz;
        float scale = max(length(axle),1e-8);
        vec3 axis = axle/scale;
        // A vertical do mundo projetada no plano da roda elimina a rotação do pneu.
        // Com o carro de lado, evite o produto vetorial degenerado.
        vec3 ref = abs(axis.y)<0.999 ? vec3(0,1,0) : vec3(0,0,1);
        vec3 tangent = normalize(cross(ref,axis));
        vec3 up = cross(axis,tangent);
        mat3 basis = mat3(axis,tangent,up);
        p = vec4(transform[3].xyz + scale*(basis*vec3(vertex.x,offset)),1.0);
        wheelNormal = basis*normal.xyz;
    }
    gl_Position = ModelViewProjection*p;
    gl_Position.z += 2.0*(targetDepth-0.5);
}
