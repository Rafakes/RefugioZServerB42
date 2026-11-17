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
	vec3 normal = normalize(vertNormal);

	vec4 texSample = texture2D(Texture, texCoords);

	if(texSample.w < 0.01)
	{
	    discard;
	}

	vec3 col = wssLegendary(texSample.xyz, texCoords);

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
