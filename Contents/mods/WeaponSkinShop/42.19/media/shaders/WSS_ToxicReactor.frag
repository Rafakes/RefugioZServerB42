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

    vec3 indigo = vec3(0.09,0.07,0.30);
    vec3 violet = vec3(0.38,0.15,0.76);
    vec3 cobalt = vec3(0.16,0.33,0.76);
    vec3 lime = vec3(0.76,1.0,0.10);
    float sheen = 0.5 + 0.5*sin(uv.x*24.0+uv.y*27.0);
    vec3 paint = mix(indigo,mix(violet,cobalt,sheen),0.68+0.14*sin(uv.y*62.0));
    vec2 p = uv*vec2(6.0,8.0);
    p.x += 0.28*floor(p.y);
    vec2 panel = fract(p)-0.5;
    float surround = box(panel,vec2(0.43,0.32),0.11);
    float strip = box(panel+vec2(0.025,0.11),vec2(0.33,0.075),0.065);
    vec2 cell = vec2(fract((panel.x+0.5)*5.0)-0.5,panel.y-0.10);
    float vents = box(cell,vec2(0.29,0.072),0.05)*(1.0-smoothstep(0.32,0.36,abs(panel.x)));
    paint = mix(paint,indigo,surround*0.57);
    float energy = pow(0.5+0.5*sin(uv.x*82.0+uv.y*97.0+sin(uv.y*130.0)),4.0);
    paint = mix(paint,mix(lime,vec3(0.99,1.0,0.66),energy*0.86),max(strip,vents));
    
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
