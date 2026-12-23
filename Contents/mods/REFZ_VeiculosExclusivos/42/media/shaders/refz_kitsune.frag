#version 330
#include "util/math"
#include "util/SphereMap"
#include "vehicle_common.frag"
in vec2 baseUV, texCoords1;
in vec3 surface, eye;
uniform sampler2D Texture0, TextureMask, TextureLights, TextureRust;
uniform sampler2D TextureDamage1Shell, TextureDamage2Shell, TextureDamage1Overlay, TextureDamage2Overlay;
uniform sampler2D TextureReflectionA, TextureReflectionB;
uniform float TextureRustA;
uniform vec4 TexturePainColor;
uniform vec3 AmbientColour, ReflectionParam;
uniform vec3 TintColour = vec3(1.0);
uniform vec3 Light0Direction, Light0Colour;
uniform vec3 Light1Direction, Light1Colour;
uniform vec3 Light2Direction, Light2Colour;
uniform vec3 Light3Direction, Light3Colour;
uniform vec3 Light4Direction, Light4Colour;
uniform mat4 TextureDamage1Enables1, TextureDamage1Enables2, TextureDamage2Enables1, TextureDamage2Enables2;
uniform mat4 TextureLightsEnables1, TextureLightsEnables2;
uniform mat4 MatBlood1Enables1, MatBlood1Enables2, MatBlood2Enables1, MatBlood2Enables2;
out vec4 result;

float channel(int zone, mat4 first, mat4 second) {
    if (zone < 0) return 0.0;
    if (zone < 16) return first[zone/4][zone%4];
    return second[zone/4-4][zone%4];
}
vec3 lamp(vec3 n, vec3 dir, vec3 color) {
    float strength = max(0.0, dot(n, normalize(dir)));
    quantise(strength, 3.0);
    return strength * color;
}
in vec3 localPos;
void main() {
    // UV1 stores a material index and one of the vehicle's 27 damage/light zones.
    int kind = int(floor(texCoords1.x));
    int zone = int(floor(fract(texCoords1.x)*32.0));
    vec3 n = normalize(surface);
    vec3 light = AmbientColour;
    light += lamp(n, Light0Direction, Light0Colour);
    light += lamp(n, Light1Direction, Light1Colour);
    light += lamp(n, Light2Direction, Light2Colour);
    light += lamp(n, Light3Direction, Light3Colour);
    light += lamp(n, Light4Direction, Light4Colour);
    vec3 shade = clamp(light,0.0,1.0)*desaturate(TintColour,0.3);
    // Kitsune usa o canto inferior esquerdo para os materiais originais do R34.
    // O marcador magenta identifica a orientação vertical da textura.
    bool top = distance(textureLod(Texture0,vec2(20.0/1024.0),0.0).rgb,vec3(1.,0.,1.)) < 0.1;
    vec2 sampleUV = baseUV*0.5 + vec2(0.,top ? 0.5 : 0.);
    vec3 rgb = texture(Texture0,sampleUV).rgb*shade;
    vec2 px = vec2(0.);
    float ink = 0.;
    float ax = abs(localPos.x);
    if ((kind==1 || kind==2) && localPos.y < -18.0 && localPos.z > 3.0) {
        px = vec2(568.0+27.0*localPos.x,384.0-27.0*(localPos.y+20.9));
        ink = 1.;
    } else if (kind==2 && zone==25) {
        px = vec2(768.0-32.0*localPos.x,768.0+34.5*(localPos.y-15.15));
        vec2 weave = localPos.xy*2.8;
        float phase = (weave.x+weave.y)*0.5;
        float twill = 0.015*cos(6.2831853*phase)*(1.-smoothstep(.2,.6,fwidth(phase)));
        rgb = (vec3(.058,.060,.105)+twill)*shade;
        ink = 1.-smoothstep(7.10,7.58,ax);
    } else if (kind==1) {
        rgb = vec3(.051,.055,.132)*shade*(.80+.45*baseUV.x);
        if (ax>6.4 && localPos.z<1.6) {
            px = vec2(512.0+sign(localPos.x)*localPos.y*21.5,132.0-localPos.z*22.4);
            ink = smoothstep(6.4,7.5,ax)*(1.-smoothstep(0.65,1.6,localPos.z));
        } else if (localPos.z>3.45 && localPos.y > -10.2 && localPos.y < 3.3) {
            px = vec2(150.-localPos.x*18.,411.+(localPos.y+3.)*14.);
            ink = smoothstep(3.45,3.8,localPos.z)*(1.-smoothstep(6.1,7.2,ax));
        }
    }
    if (ink>0.) {
        vec2 uv = px/1024.;
        if (!top) uv.y=1.-uv.y;
        vec3 graphic = textureLod(Texture0,uv,0.).rgb;
        rgb=mix(rgb,graphic*shade,ink);
    }
    vec2 r = SphereMap(n,eye);
    vec3 sky = mix(texture(TextureReflectionB,r).rgb,texture(TextureReflectionA,r).rgb,ReflectionParam.x);
    float alpha = 1.0;
    float power = channel(zone,TextureLightsEnables1,TextureLightsEnables2);
    float stopR = channel(21,TextureLightsEnables1,TextureLightsEnables2);
    float stopL = channel(22,TextureLightsEnables1,TextureLightsEnables2);
    float damage = channel(zone,TextureDamage1Enables1,TextureDamage1Enables2);
    float severe = channel(zone,TextureDamage2Enables1,TextureDamage2Enables2);
    // Independent of the paint atlas, so weathering never repeats across trim.
    vec2 p = vec2(localPos.x*0.024+localPos.y*0.01,localPos.z*0.032-localPos.y*0.009)+0.5;
    vec3 wear = texture(TextureRust,clamp(p,0.001,0.999)).rgb;
    if (kind==1 || kind==2) {
        float fresnel = pow(1.0-abs(dot(n,normalize(eye))),3.0);
        rgb += sky*(0.035+0.14*fresnel)*ReflectionParam.z;
        if (kind==1) {
            float low = 1.0-smoothstep(-7.0,1.0,localPos.z);
            float oxide = smoothstep(0.65,0.79,wear.r+0.14*low)*TextureRustA;
            rgb = mix(rgb,vec3(0.32,0.16,0.085)*shade,oxide);
        }
        float scratch = clamp(damage*wear.g+severe*wear.b,0.0,1.0);
        rgb = mix(rgb,vec3(0.24,0.25,0.26)*shade,scratch);
        float blood = channel(zone,MatBlood1Enables1,MatBlood1Enables2);
        rgb = mix(rgb,vec3(0.24,0.022,0.014)*shade,blood*smoothstep(0.64,0.8,wear.b));
    } else if (kind==3 || kind==4) {
        rgb = mix(rgb,sky,0.12+0.30*ReflectionParam.y);
        alpha = kind==4 ? 0.18 : (zone==11 ? 0.26 : (zone==10 ? 0.40 : 0.31));
        alpha *= 1.0-severe;
    } else if (kind==5) {
        rgb = mix(rgb,vec3(1.0,0.97,0.88),power);
    } else if (kind==6) {
        float brake = zone==19 ? stopR : stopL;
        rgb += vec3(0.38,0.014,0.008)*power + vec3(0.86,0.16,0.042)*brake;
    } else if (kind==7) {
        rgb += vec3(0.95,0.11,0.02)*max(stopL,stopR);
    }
    result = vec4(rgb,alpha*TexturePainColor.a);
}
