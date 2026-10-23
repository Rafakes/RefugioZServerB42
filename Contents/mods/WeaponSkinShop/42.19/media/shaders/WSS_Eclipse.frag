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
	vec3 normal = normalize(vertNormal);

	vec4 texSample = texture2D(Texture, texCoords);

	if(texSample.w < 0.01)
	{
	    discard;
	}

	vec3 col = wssEclipse(texSample.xyz, texCoords);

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
