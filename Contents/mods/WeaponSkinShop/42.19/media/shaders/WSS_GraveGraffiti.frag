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

    vec3 soot = vec3(0.087,0.116,0.114);
    vec3 oxide = vec3(0.79,0.12,0.055);
    vec3 bone = vec3(0.94,0.86,0.69);
    float brush = sin(uv.x*44.0 + uv.y*27.0 + sin(uv.y*31.0)*0.64);
    float sweep = smoothstep(-0.68,0.73,sin(uv.x*18.0-uv.y*24.0));
    vec3 paint = mix(soot,oxide,smoothstep(0.21,0.83,brush)*sweep*(0.70+0.30*grain));
    float scrape = sin(uv.x*209.0 - uv.y*17.0 + sin(uv.y*89.0)*0.42);
    float scratches = smoothstep(0.91,0.99,scrape)*smoothstep(0.18,0.78,sin(uv.y*64.0+uv.x*23.0));
    paint = mix(paint,bone,scratches*0.59);
    vec2 cell = floor(uv*7.0);
    vec2 mark = fract(uv*7.0)-0.5;
    float angle = (hash(cell)-0.5)*0.68;
    mark = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*mark;
    vec2 badge = mark*2.54;
    float seal = fill(length(badge*vec2(0.96,0.88))-0.92);
    paint = mix(paint,oxide,seal*0.68);
    paint = mix(paint,bone,skull(badge)*(0.62+0.38*grain));
    float dash = line(mark,vec2(-0.35,0.40),vec2(0.34,0.49),0.008);
    paint = mix(paint,bone,dash*sweep*0.74);
    
    float coverage = smoothstep(0.014,0.11,luma);
    float wear = smoothstep(0.52,0.95,luma);
    paint *= (0.75+luma*0.62)*(0.88+0.12*grain);
    return clamp(mix(base,paint,coverage*(0.96-wear*0.30)),0.0,1.0);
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
