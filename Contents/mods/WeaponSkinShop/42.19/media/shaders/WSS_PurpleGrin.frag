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


vec3 clown(vec3 base, vec2 p) {
    vec3 ink = vec3(0.045,0.034,0.076);
    vec3 ivory = vec3(0.99,0.95,0.87);
    vec3 lime = vec3(0.54,0.93,0.19);
    vec3 scarlet = vec3(0.96,0.055,0.24);
    float dome = length((p-vec2(0.0,0.15))*vec2(1.44,1.13))-0.82;
    float jaw = length((p+vec2(0.0,0.35))*vec2(1.83,1.37))-0.66;
    float face = min(dome,jaw);
    base = mix(base,ink,fill(face-0.085));
    base = mix(base,ivory,fill(face));
    vec2 eye = vec2(abs(p.x)-0.25,p.y-0.30);
    eye.y -= eye.x*0.51;
    float makeup = abs(eye.x)*1.20 + abs(eye.y)*0.81 - 0.25;
    base = mix(base,ink,fill(makeup-0.04));
    base = mix(base,lime,fill(makeup));
    float pupil = length((eye+vec2(0.033,0.012))*vec2(1.63,1.18))-0.084;
    base = mix(base,ink,fill(pupil));
    float eyebrow = line(eye,vec2(-0.10,0.10),vec2(0.16,0.28),0.039);
    base = mix(base,ink,eyebrow);
    vec2 smile = vec2(p.x,p.y+0.28-0.73*p.x*p.x);
    float mouth = length(smile*vec2(1.32,2.98))-0.49;
    base = mix(base,ink,fill(mouth-0.093));
    base = mix(base,scarlet,fill(mouth-0.045));
    base = mix(base,ink,fill(mouth+0.060));
    vec2 teeth = vec2(smile.x,smile.y-0.040);
    base = mix(base,ivory,box(teeth,vec2(0.237,0.055),0.04));
    base = mix(base,scarlet,box(smile+vec2(0.0,0.077),vec2(0.126,0.044),0.031));
    float nose = length(p-vec2(0.0,0.006))-0.143;
    base = mix(base,ink,fill(nose-0.038));
    base = mix(base,scarlet,fill(nose));
    base = mix(base,vec3(1.0,0.64,0.68),fill(length(p-vec2(-0.041,0.050))-0.037));
    return base;
}

vec3 purplePaint(vec2 p, vec2 uv) {
    vec3 metal = vec3(0.15,0.14,0.20);
    vec3 violet = vec3(0.40,0.10,0.73);
    vec3 magenta = vec3(0.88,0.17,0.96);
    float spray = sin(p.x*2.7 + cos(p.y*2.1)*0.78) * 0.69 + sin(p.y*4.8-p.x*1.8)*0.31;
    vec3 paint = mix(metal,violet,smoothstep(0.15,0.61,spray));
    paint = mix(paint,magenta,smoothstep(0.52,0.91,spray));
    vec2 cell = floor(p*2.60);
    vec2 jitter = (vec2(hash(cell+0.19),hash(cell+3.41))-0.5)*0.46;
    vec2 fleck = fract(p*2.60)-0.5-jitter;
    float radius = 0.10 + 0.24*hash(cell);
    float drops = fill(length(fleck*vec2(0.78,1.36))-radius);
    float worn = hash(floor(uv*720.0));
    return mix(paint,magenta,drops*(0.38+worn*0.45)*step(0.27,hash(cell+2.1)));
}

vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base,vec3(0.299,0.587,0.114));
    vec3 paint = purplePaint(uv*19.0,uv);
    vec2 center = floor(uv*6.0);
    vec2 p = fract(uv*6.0)-0.5;
    float angle = (hash(center)-0.5)*0.54;
    p = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
    paint = clown(paint,p*vec2(2.75,2.2));
    float wear = smoothstep(0.49,0.95,luma);
    return mix(base,paint*(0.72+luma*0.65),smoothstep(0.015,0.113,luma)*(0.96-wear*0.29));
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
