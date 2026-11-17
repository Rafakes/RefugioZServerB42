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

    vec3 indigo = vec3(0.09,0.07,0.30);
    vec3 violet = vec3(0.38,0.15,0.76);
    vec3 cobalt = vec3(0.16,0.33,0.76);
    vec3 lime = vec3(0.76,1.0,0.10);
    float sheen = 0.5 + 0.5*sin(uv.x*24.0+uv.y*27.0);
    vec3 paint = mix(indigo,mix(violet,cobalt,sheen),0.68+0.14*sin(uv.y*62.0));
    vec2 p = uv*vec2(6.0,8.0);
    p.x += 0.28*floor(p.y);
    vec2 panel = fract(p)-0.5;
    float surround = box(panel,vec2(0.43,0.32),0.11);
    float strip = box(panel+vec2(0.025,0.11),vec2(0.33,0.075),0.065);
    vec2 cell = vec2(fract((panel.x+0.5)*5.0)-0.5,panel.y-0.10);
    float vents = box(cell,vec2(0.29,0.072),0.05)*(1.0-smoothstep(0.32,0.36,abs(panel.x)));
    paint = mix(paint,indigo,surround*0.57);
    float energy = pow(0.5+0.5*sin(uv.x*82.0+uv.y*97.0+sin(uv.y*130.0)),4.0);
    paint = mix(paint,mix(lime,vec3(0.99,1.0,0.66),energy*0.86),max(strip,vents));
    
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
