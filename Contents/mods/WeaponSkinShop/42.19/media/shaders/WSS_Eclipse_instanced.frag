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

// Original industrial ceramic finish; no external skin artwork.
vec3 wssEclipse(vec3 base, vec2 uv)
{
    float luminance = dot(base, vec3(0.299, 0.587, 0.114));
    float surface = smoothstep(0.025, 0.12, luminance);
    float shade = clamp(0.68 + 0.45 * luminance, 0.0, 1.0);
    vec2 grid = fract(uv * vec2(5.0, 4.0));
    float seam = 1.0 - smoothstep(0.014, 0.030, min(grid.x, grid.y));
    float panel = step(0.70, fract(uv.x * 2.0 + uv.y * 3.0));
    float band = 0.0;
    vec2 cell = fract(uv * vec2(4.0, 3.0)
                        + vec2(mod(floor(uv.y * 3.0), 2.0) * 0.5, 0.0));
    float diamond = abs(cell.x - 0.5) + abs(cell.y - 0.5);
    panel = 1.0 - smoothstep(0.33, 0.37, diamond);
    band = (1.0 - smoothstep(0.012, 0.025, abs(diamond - 0.40)))
             * step(0.58, cell.x);
    vec3 coating = mix(vec3(0.055, 0.06, 0.085), vec3(0.31, 0.13, 0.46), panel);
    coating = mix(coating, vec3(0.76, 0.59, 0.25), band);
    coating = mix(coating, vec3(0.31, 0.13, 0.46), seam * 0.65);
    // Preserve highlights / baked wear in the source rather than flattening it.
    coating *= shade;
    coating = mix(coating, base, smoothstep(0.82, 0.98, luminance) * 0.12);
    return clamp(mix(base * 0.72, coating, surface), 0.0, 1.0);
}

void main()
{
	GET_INSTANCED_STRUCT(inst);

	vec3 normal = normalize(vertNormal);

	vec4 texSample = SAMPLE_TEXTURE_ARRAY(texCoords, inst);

	if (texSample.w < 0.01)
	    discard;

	vec3 col = wssEclipse(texSample.xyz, texCoords);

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
