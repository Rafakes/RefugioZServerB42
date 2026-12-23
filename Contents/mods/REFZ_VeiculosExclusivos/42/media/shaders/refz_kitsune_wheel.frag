#version 330
// Copia do rz_brake_wheel (RZVehicles) para carros com mais de uma skin.
// Quem usa TextureRust e tratado pelo jogo como shader de veiculo (Shader.isVehicleShader)
// e recebe em Texture0 a skin ATUAL do carro. No rz_brake_wheel a roda guarda a skin de
// quando o modelo foi montado e fica com a cor antiga depois de trocar a cor.
#include "util/math"
in vec2 wheelUV;
in vec3 rimPosition;
in vec3 wheelNormal;
flat in int finish;
uniform sampler2D Texture0;
uniform sampler2D TextureRust;
uniform float TextureRustA;
uniform vec4 TexturePainColor;
uniform vec3 TintColour, AmbientColour;
uniform vec3 Light0Direction, Light1Direction, Light2Direction, Light3Direction, Light4Direction;
uniform vec3 Light0Colour, Light1Colour, Light2Colour, Light3Colour, Light4Colour;
out vec4 result;
vec3 contribution(vec3 n, vec3 dir, vec3 color) {
    float a=max(0.0,dot(n,dir*inversesqrt(max(dot(dir,dir),1e-8))));
    quantise(a,3.0);
    return a*color;
}
void main() {
    vec3 n=normalize(wheelNormal);
    vec3 light=AmbientColour+contribution(n,Light0Direction,Light0Colour)
        +contribution(n,Light1Direction,Light1Colour)+contribution(n,Light2Direction,Light2Colour)
        +contribution(n,Light3Direction,Light3Colour)+contribution(n,Light4Direction,Light4Colour);
    // A faixa inferior da pintura contém a cor principal de cada Kitsune.
    bool top=distance(textureLod(Texture0,vec2(20.0/1024.0),0.).rgb,vec3(1.,0.,1.))<0.1;
    vec2 sampleUV=0.5*wheelUV+vec2(0.,top ? 0.5 : 0.);
    vec3 color=texture(Texture0,sampleUV).rgb;
    if (finish<0) {
        float v=top ? wheelUV.y : 1.-wheelUV.y;
        bool metal=abs(v-0.17)<0.005 && wheelUV.x>0.88;
        bool decal=v<0.13 && wheelUV.x>0.62;
        // Coordenadas locais da malha do R34, antes de esterçar ou girar a roda.
        float radius=length(rimPosition.yz);
        bool face=abs(rimPosition.x)>0.54 && radius>0.74;
        bool lip=radius>2.145;
        if ((metal && (face || lip)) || decal) {
            vec3 paint=textureLod(Texture0,vec2(0.5,top ? 300./1024. : 724./1024.),0.).rgb;
            float metalLight=clamp(0.44+color.g*1.35,0.5,1.12);
            color=paint*(decal ? 1.0 : metalLight);
        }
    }
    // Nunca verdadeiro (ferrugem vai de 0 a 1): so mantem TextureRust ativo no shader.
    if (TextureRustA<-1.0) color=texture(TextureRust,wheelUV).rgb;
    if (finish>=0) {
        int palette=finish/3;
        color=palette==0 ? vec3(0.63,0.12,0.10) : (palette==1 ? vec3(0.75,0.53,0.16) : vec3(0.32,0.34,0.36));
        if (finish%3==1) color*=1.17;
        if (finish%3==2) color*=0.35;
        color*=0.88+0.12*n.y;
    }
    result=vec4(color*clamp(light,0.,1.)*desaturate(TintColour,0.3),TexturePainColor.a);
}
