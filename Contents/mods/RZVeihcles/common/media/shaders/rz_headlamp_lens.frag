#version 330
// RZ original shader; no lamp emission, damage masks or window-state coupling.
in vec3 lensNormal;
in vec2 lensUV;
uniform sampler2D Texture;
uniform vec3 AmbientColour;
uniform vec3 Light0Direction;
uniform vec3 Light0Colour;
uniform vec3 Light1Direction;
uniform vec3 Light1Colour;
uniform vec3 Light2Direction;
uniform vec3 Light2Colour;
uniform vec3 Light3Direction;
uniform vec3 Light3Colour;
uniform vec3 Light4Direction;
uniform vec3 Light4Colour;
uniform float Alpha;
out vec4 fragColor;
vec3 safeUnit(vec3 v) { return v * inversesqrt(max(dot(v,v), 0.000001)); }
vec3 sheen(vec3 n, vec3 direction, vec3 colour) {
    vec3 l = safeUnit(direction);
    float diffuse = max(dot(n,l),0.0);
    float glint = pow(max(dot(n,safeUnit(l+vec3(0.0,0.0,1.0))),0.0),48.0);
    return colour * (0.2*diffuse + 1.4*glint);
}
void main() {
    vec4 lens = texture(Texture,lensUV);
    vec3 n = safeUnit(lensNormal);
    vec3 colour = lens.rgb * AmbientColour;
    colour += sheen(n,Light0Direction,Light0Colour);
    colour += sheen(n,Light1Direction,Light1Colour);
    colour += sheen(n,Light2Direction,Light2Colour);
    colour += sheen(n,Light3Direction,Light3Colour);
    colour += sheen(n,Light4Direction,Light4Colour);
    fragColor = vec4(clamp(colour,0.0,1.0), lens.a * Alpha);
}
