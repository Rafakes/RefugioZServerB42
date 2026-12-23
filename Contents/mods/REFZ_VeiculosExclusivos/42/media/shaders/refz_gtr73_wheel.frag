#version 330
#include "util/math"
in vec2 wheelUV;
in vec3 wheelNormal;
uniform sampler2D Texture0;
uniform sampler2D TextureRust;
uniform float TextureRustA;
uniform vec4 TexturePainColor;
uniform vec3 TintColour, AmbientColour;
uniform vec3 Light0Direction, Light1Direction, Light2Direction, Light3Direction, Light4Direction;
uniform vec3 Light0Colour, Light1Colour, Light2Colour, Light3Colour, Light4Colour;
out vec4 result;
vec3 contribution(vec3 n, vec3 dir, vec3 color) {
    float a=max(0.0,dot(n,dir*inversesqrt(max(dot(dir,dir),1e-8))));
    quantise(a,3.0);
    return a*color;
}
void main() {
    vec3 n=normalize(wheelNormal);
    vec3 light=AmbientColour+contribution(n,Light0Direction,Light0Colour)
        +contribution(n,Light1Direction,Light1Colour)+contribution(n,Light2Direction,Light2Colour)
        +contribution(n,Light3Direction,Light3Colour)+contribution(n,Light4Direction,Light4Colour);
    vec3 color=texture(Texture0,wheelUV).rgb;
    // Como em refz_skin_wheel, TextureRust ativo faz a roda receber a skin atual.
    if (TextureRustA < -1.0) color=texture(TextureRust,wheelUV).rgb;
    result=vec4(color*clamp(light,0.,1.)*desaturate(TintColour,0.3),TexturePainColor.a);
}
