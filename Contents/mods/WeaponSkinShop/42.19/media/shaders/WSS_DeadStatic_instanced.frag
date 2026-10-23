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

// Original punk graffiti: irregular faces, spray, drips and scratched paint.
float wssHash(vec2 p)
{
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float wssStroke(float distanceToStroke, float width)
{
    return 1.0 - smoothstep(width * 1.20, width * 1.20 + 0.014, distanceToStroke);
}
float wssLine(vec2 p, vec2 a, vec2 b, float width)
{
    vec2 v = b - a;
    float t = clamp(dot(p - a, v) / dot(v, v), 0.0, 1.0);
    return wssStroke(length(p - a - t * v), width);
}
float wssCross(vec2 p)
{
    return max(wssLine(p, vec2(-0.032, -0.038), vec2(0.034, 0.035), 0.016),
               wssLine(p, vec2(-0.035, 0.030), vec2(0.037, -0.034), 0.016));
}
vec3 wssDeadStatic(vec3 base, vec2 uv)
{
    float luminance = dot(base, vec3(0.299, 0.587, 0.114));
    float surface = smoothstep(0.025, 0.12, luminance);
    // Lift paint midtones only; the vanilla main() still applies all scene lighting.
    float shade = clamp(0.68 + 0.45 * luminance, 0.0, 1.0);
    vec2 cell = floor(uv * 5.0);
    vec2 p = fract(uv * 5.0) - 0.5;
    float angle = (wssHash(cell) - 0.5) * 0.60;
    p = mat2(cos(angle), -sin(angle), sin(angle), cos(angle)) * p;
    // Low-amplitude wobble keeps the marker lines visibly irregular.
    p += vec2(sin(p.y * 29.0), sin(p.x * 23.0)) * 0.006;
    float ring = wssStroke(abs(length(p) - 0.31), 0.016);
    float eyes = max(wssCross(p - vec2(-0.10, 0.08)),
                         wssCross((p - vec2(0.105, 0.06)) * 0.85));
    float mouth = wssLine(p, vec2(-0.16, -0.12), vec2(0.16, -0.10), 0.016);
    mouth = max(mouth, wssLine(p, vec2(-0.12, -0.16), vec2(-0.11, -0.075), 0.014));
    mouth = max(mouth, wssLine(p, vec2(-0.045, -0.15), vec2(-0.035, -0.07), 0.014));
    mouth = max(mouth, wssLine(p, vec2(0.035, -0.15), vec2(0.045, -0.06), 0.014));
    mouth = max(mouth, wssLine(p, vec2(0.11, -0.14), vec2(0.12, -0.07), 0.014));
    float face = max(ring, max(eyes, mouth));
    float drip = wssLine(p, vec2(0.20, -0.23), vec2(0.20, -0.43), 0.012);
    drip = max(drip, wssLine(p, vec2(-0.11, -0.29), vec2(-0.10, -0.37), 0.009));
    float grain = wssHash(floor(uv * 256.0));
    face = max(face, drip) * (0.90 + 0.10 * grain);
    float patch = smoothstep(0.28, 0.68, sin(uv.x * 37.0 + sin(uv.y * 29.0) * 1.8));
    float flecks = step(0.93, wssHash(floor(uv * 96.0))) * (0.4 + 0.6 * grain);
    float slash = wssStroke(abs(p.y - p.x * 0.75 - 0.37), 0.010);
    slash *= step(0.18, abs(p.x));
    vec3 coating = mix(vec3(0.055, 0.055, 0.065), vec3(1.0, 0.025, 0.055), patch * 0.90);
    coating = mix(coating, vec3(1.0, 0.025, 0.055), max(flecks, slash) * 0.88);
    
    coating = mix(coating, vec3(0.98, 0.97, 0.92), face);
    // Original baked scratches and lighting remain visible through the paint.
    coating *= shade;
    coating = mix(coating, base, smoothstep(0.82, 0.98, luminance) * 0.12);
    return clamp(mix(base * 0.75, coating, surface), 0.0, 1.0);
}

void main()
{
	GET_INSTANCED_STRUCT(inst);

	vec3 normal = normalize(vertNormal);

	vec4 texSample = SAMPLE_TEXTURE_ARRAY(texCoords, inst);

	if (texSample.w < 0.01)
	    discard;

	vec3 col = wssDeadStatic(texSample.xyz, texCoords);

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
