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


float wssHash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base, vec3(0.299, 0.587, 0.114));

    // Align blended clusters to a coarse pixel grid for authentic stepped edges.
    vec2 pixel = floor(uv * 80.0);
    vec2 cluster = floor(pixel / 6.0);
    vec2 local = fract(pixel / 6.0);
    float largePatch = mix(wssHash(cluster), wssHash(cluster + vec2(1.0, 0.0)), local.x);
    float nextPatch = mix(wssHash(cluster + vec2(0.0, 1.0)), wssHash(cluster + 1.0), local.x);
    float pattern = mix(largePatch, nextPatch, local.y) * 0.85 + wssHash(pixel) * 0.15;
    vec3 paint = vec3(0.77, 0.64, 0.44);
    if (pattern < 0.41) paint = vec3(0.52, 0.41, 0.28);
    if (pattern < 0.28) paint = vec3(0.27, 0.22, 0.17);
    if (pattern > 0.63) paint = vec3(0.91, 0.81, 0.61);
    
    // Keep baked recesses, wear and light from the original diffuse map.
    float shade = 0.58 + 0.65 * luma;
    float grit = wssHash(floor(uv * 448.0));
    paint *= shade * (0.92 + 0.08 * grit);
    float coverage = smoothstep(0.019, 0.115, luma);
    return clamp(mix(base, paint, coverage * 0.94), 0.0, 1.0);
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
