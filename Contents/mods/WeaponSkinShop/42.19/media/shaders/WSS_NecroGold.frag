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
float wssFill(float d) { return 1.0 - smoothstep(-0.008, 0.008, d); }
float wssLine(vec2 p, vec2 a, vec2 b, float w) {
    vec2 v = b-a;
    return wssFill(length(p-a-clamp(dot(p-a,v)/dot(v,v),0.0,1.0)*v)-w);
}
vec3 wssLegendary(vec3 base, vec2 uv) {
    float lum = dot(base, vec3(0.299,0.587,0.114));
    vec2 cell = floor(uv * 8.0);
    vec2 p = fract(uv * 8.0)-0.5;
    float angle = (wssHash(cell)-0.5)*0.32;
    p = mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p;
    float dome = length((p-vec2(0.0,0.055))/vec2(0.225,0.235))-1.0;
    float cheek = length((p-vec2(0.0,-0.075))/vec2(0.245,0.12))-1.0;
    float jaw = max(abs(p.x)-0.145, abs(p.y+0.18)-0.105);
    float skull = wssFill(min(min(dome*0.22,cheek*0.12),jaw));
    vec2 eye = vec2(abs(p.x)-0.096,p.y-0.015);
    eye.y += eye.x*0.28;
    float sockets = wssFill(length(eye/vec2(0.069,0.057))*0.057-0.057);
    float nose = wssFill(max(abs(p.x)*0.9-(p.y+0.16)*0.38,abs(p.y+0.10)-0.047));
    float teeth = wssFill(abs(p.y+0.178)-0.011);
    float gaps = wssFill(abs(fract((p.x+0.145)*17.0)-0.5)*0.059-0.005);
    gaps *= wssFill(max(abs(p.x)-0.133,abs(p.y+0.205)-0.055));
    float bone = skull*(1.0-max(max(sockets,nose),max(teeth,gaps)));
    float halo = wssFill(abs(length(p-vec2(0.0,0.015))-0.365)-0.006);
    float cracks = abs(sin(uv.x*53.0 + sin(uv.y*31.0)*2.7));
    float veins = (1.0-smoothstep(0.015,0.055,cracks))*0.55;
    float grain = wssHash(floor(uv*512.0));
    vec3 accent = vec3(0.95,0.63,0.15);
    vec3 metal = vec3(0.25,0.15,0.045);
    vec3 boneColour = vec3(1.0,0.83,0.40);
    float ornament = 0.0;
    // Five-point crown above the gilded skull.
    ornament = wssLine(p,vec2(-0.18,0.27),vec2(-0.16,0.39),0.014);
    ornament = max(ornament,wssLine(p,vec2(-0.16,0.39),vec2(-0.08,0.30),0.014));
    ornament = max(ornament,wssLine(p,vec2(-0.08,0.30),vec2(0.0,0.43),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.0,0.43),vec2(0.08,0.30),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.08,0.30),vec2(0.16,0.39),0.014));
    ornament = max(ornament,wssLine(p,vec2(0.16,0.39),vec2(0.18,0.27),0.014));
    ornament = max(ornament,wssLine(p,vec2(-0.18,0.27),vec2(0.18,0.27),0.016));
    float panels = smoothstep(-0.35,0.65,sin(uv.x*19.0-uv.y*27.0));
    vec3 coat = mix(vec3(0.024,0.029,0.042),metal,panels*0.7);
    coat = mix(coat,accent,veins);
    coat = mix(coat,accent,max(halo*0.48,ornament));
    coat = mix(coat,boneColour,bone);
    // Small bright pupils sit within dark sockets, rather than filling the eyes.
    float pupils = wssFill(length(vec2(abs(p.x)-0.096,p.y-0.015))-0.018)*sockets;
    coat = mix(coat,accent,pupils);
    coat *= (0.72+lum*0.38)*(0.96+grain*0.04);
    return clamp(mix(base*0.72,coat,smoothstep(0.025,0.12,lum)),0.0,1.0);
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
