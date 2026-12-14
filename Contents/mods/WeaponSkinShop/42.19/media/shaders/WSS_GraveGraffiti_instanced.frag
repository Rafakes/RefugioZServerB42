#version 430 core

#include "util/instancing"

in vec3 vertColour;
in vec3 vertNormal;
in vec2 texCoords;

out vec4 colour;

DECLARE_INSTANCING_FRAG

BEGIN_INSTANCING

vec3 LightDirection[5];

vec3 LightColour[5];

mat4 MatrixPalette[60];

mat4 transform;
mat4 mvp;

vec2 UVScale;
float targetDepth;
float DepthBias;

vec3 TintColour;
float HighResDepthMultiplier; // 0.5 when drawing models to double-sized chunk textures

vec3 AmbientColour;
float Alpha;

float LightingAmount;
float HueChange;
bool FlipNormal;

END_INSTANCING

#include "util/math"
#include "util/hueShift"

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float fill(float d) { return 1.0 - smoothstep(-0.018, 0.018, d); }
float box(vec2 p, vec2 size, float corner) {
    vec2 d = abs(p) - size + corner;
    return fill(length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - corner);
}
float line(vec2 p, vec2 a, vec2 b, float width) {
    vec2 axis = b-a;
    return fill(length(p-a-clamp(dot(p-a,axis)/dot(axis,axis),0.0,1.0)*axis)-width);
}
float skull(vec2 p) {
    float dome = fill(length((p-vec2(0.0,0.17))*vec2(1.45,1.5))-0.72);
    float jaw = box(p+vec2(0,0.45),vec2(0.32,0.37),0.14);
    float eyes = fill(length((vec2(abs(p.x),p.y)-vec2(0.21,0.07))*vec2(1.0,1.15))-0.135);
    float nose = box(vec2(p.x*1.4,p.y+0.21),vec2(0.09,0.093),0.04);
    float teeth = box(vec2(fract((p.x+0.30)*8.0)-0.5,p.y+0.64),vec2(0.09,0.2),0.01);
    return max(dome,jaw)*(1.0-max(max(eyes,nose),teeth));
}


vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base,vec3(0.299,0.587,0.114));
    float grain = hash(floor(uv*750.0));

    vec3 soot = vec3(0.087,0.116,0.114);
    vec3 oxide = vec3(0.79,0.12,0.055);
    vec3 bone = vec3(0.94,0.86,0.69);
    float brush = sin(uv.x*44.0 + uv.y*27.0 + sin(uv.y*31.0)*0.64);
    float sweep = smoothstep(-0.68,0.73,sin(uv.x*18.0-uv.y*24.0));
    vec3 paint = mix(soot,oxide,smoothstep(0.21,0.83,brush)*sweep*(0.70+0.30*grain));
    float scrape = sin(uv.x*209.0 - uv.y*17.0 + sin(uv.y*89.0)*0.42);
    float scratches = smoothstep(0.91,0.99,scrape)*smoothstep(0.18,0.78,sin(uv.y*64.0+uv.x*23.0));
    paint = mix(paint,bone,scratches*0.59);
    vec2 cell = floor(uv*7.0);
    vec2 mark = fract(uv*7.0)-0.5;
    float angle = (hash(cell)-0.5)*0.68;
    mark = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*mark;
    vec2 badge = mark*2.54;
    float seal = fill(length(badge*vec2(0.96,0.88))-0.92);
    paint = mix(paint,oxide,seal*0.68);
    paint = mix(paint,bone,skull(badge)*(0.62+0.38*grain));
    float dash = line(mark,vec2(-0.35,0.40),vec2(0.34,0.49),0.008);
    paint = mix(paint,bone,dash*sweep*0.74);
    
    float coverage = smoothstep(0.014,0.11,luma);
    float wear = smoothstep(0.52,0.95,luma);
    paint *= (0.75+luma*0.62)*(0.88+0.12*grain);
    return clamp(mix(base,paint,coverage*(0.96-wear*0.30)),0.0,1.0);
}

void main()
{
	GET_INSTANCED_STRUCT(inst);

	vec3 normal = normalize(vertNormal);

	vec4 texSample = SAMPLE_TEXTURE_ARRAY(texCoords, inst);

	if (texSample.w < 0.01)
	    discard;

	vec3 col = wssLegendary(texSample.xyz, texCoords);

    if (inst.HueChange != 0.0)
        col = hueShift(col, inst.HueChange);

	const float QuantiseLevels = 8.0;
	vec3 lighting = vec3(0.0);

    for (int i = 0; i < 5; i++)
    {
	    vec3 dir = normalize(inst.LightDirection[i]);
	    float dotProd = max(dot(normal, dir), 0.0);
	    lighting += inst.LightColour[i] * dotProd;
    }

	lighting += inst.AmbientColour;
	lighting = min(lighting, vec3(1.0));

	col = col * inst.TintColour * lighting;

	colour = vec4(col * vertColour, texSample.w) * inst.Alpha;
}
