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
	vec3 normal = normalize(vertNormal);

	vec4 texSample = texture2D(Texture, texCoords);

	if(texSample.w < 0.01)
	{
	    discard;
	}

	vec3 col = wssMastery(texSample.xyz, texCoords, normal);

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
