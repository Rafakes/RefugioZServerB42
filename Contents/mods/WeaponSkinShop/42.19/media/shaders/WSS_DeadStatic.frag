#version 110

varying vec3 vertColour; 
varying vec3 vertNormal;
varying vec2 texCoords;

uniform sampler2D Texture;
uniform float Alpha;
uniform float LightingAmount;

uniform vec3 TintColour;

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
uniform float HueChange;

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
	vec3 normal = normalize(vertNormal);

	vec4 texSample = texture2D(Texture, texCoords);

	if(texSample.w < 0.01)
	{
	    discard;
	}

	vec3 col = wssDeadStatic(texSample.xyz, texCoords);

    float dotprod;
    if(HueChange != 0.0)
    {
        col = hueShift(col, HueChange);
    }

	const float QuantiseLevels = 8.0;
	vec3 lighting = vec3(0.0);

	dotprod = max(dot(normal, normalize(Light0Direction)), 0.0);
	
	lighting += Light0Colour * dotprod;

	dotprod = max(dot(normal, normalize(Light1Direction)), 0.0);
	
	lighting += Light1Colour * dotprod;

	dotprod = max(dot(normal, normalize(Light2Direction)), 0.0);
	
	lighting += Light2Colour * dotprod;

	dotprod = max(dot(normal, normalize(Light3Direction)), 0.0);
	
	lighting += Light3Colour * dotprod;

	dotprod = max(dot(normal, normalize(Light4Direction)), 0.0);
	
	lighting += Light4Colour * dotprod;

	lighting += AmbientColour;
	lighting.x = min(lighting.x, 1.0);
	lighting.y = min(lighting.y, 1.0);
	lighting.z = min(lighting.z, 1.0);

	vec3 tintColour = TintColour;
	col = vec3(col.x * tintColour.x * lighting.x, col.y * tintColour.y * lighting.y, col.z * tintColour.z * lighting.z);

    vec4 fragCol = vec4(Alpha * col * vertColour, Alpha * texSample.w);
	gl_FragColor = fragCol;
}
