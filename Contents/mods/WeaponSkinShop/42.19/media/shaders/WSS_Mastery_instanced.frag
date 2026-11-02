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

// Maestria: ouro polido com gravura em losangos. Mantem o desenho e o desgaste da
// textura original e realca as faces voltadas para cima com um brilho quente.
vec3 wssMastery(vec3 base, vec2 uv, vec3 normal)
{
    float luminance = dot(base, vec3(0.299, 0.587, 0.114));
    float surface = smoothstep(0.025, 0.12, luminance);
    float shade = clamp(0.55 + 0.65 * luminance, 0.0, 1.0);
    vec2 diamond = fract(vec2(uv.x * 14.0 + uv.y * 9.0, uv.x * 14.0 - uv.y * 9.0));
    float edge = min(min(diamond.x, 1.0 - diamond.x), min(diamond.y, 1.0 - diamond.y));
    float engrave = 1.0 - smoothstep(0.03, 0.07, edge);
    float sheen = pow(clamp(0.5 + 0.5 * normal.y, 0.0, 1.0), 3.0);
    vec3 gold = mix(vec3(0.62, 0.42, 0.10), vec3(1.0, 0.86, 0.45), sheen);
    vec3 coating = mix(gold, vec3(0.10, 0.07, 0.03), engrave * 0.55);
    coating *= shade;
    coating += vec3(0.25, 0.20, 0.10) * smoothstep(0.75, 1.0, sheen);
    return clamp(mix(base * 0.72, coating, surface), 0.0, 1.0);
}

void main()
{
	GET_INSTANCED_STRUCT(inst);

	vec3 normal = normalize(vertNormal);

	vec4 texSample = SAMPLE_TEXTURE_ARRAY(texCoords, inst);

	if (texSample.w < 0.01)
	    discard;

	vec3 col = wssMastery(texSample.xyz, texCoords, normal);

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
