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

    // Warped bands with branching pointed breaks and a narrow vermilion edge.
    vec2 p = uv * 17.0;
    float flow = p.x + p.y * 0.64 + sin(p.y * 1.43) * 0.76 + sin(p.x * 1.68 + p.y * 0.93) * 0.27;
    float stripe = abs(fract(flow) - 0.5);
    float width = 0.16 + sin(p.y * 1.28 + p.x * 0.53) * 0.075;
    float fork = abs(fract(flow + 0.14 + 0.12 * cos(p.y * 1.36)) - 0.5);
    float fur = min(stripe - width, max(fork - 0.035, sin(p.y * 1.36) * 0.21));
    vec3 paint = mix(vec3(0.095, 0.034, 0.043), vec3(0.82, 0.095, 0.125), 1.0-smoothstep(-0.019, 0.022, fur));
    paint = mix(paint, vec3(1.0, 0.27, 0.19), (1.0-smoothstep(0.01, 0.045, abs(fur))) * 0.38);
    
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
