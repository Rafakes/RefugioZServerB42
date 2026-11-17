"""Bake the three reference-inspired M4A1 finishes onto the game's meshes."""
import argparse
from pathlib import Path

import moderngl
from PIL import Image, ImageDraw, ImageFont

from build_m4a1_seafoam import MEDIA, MAGAZINE, M4_TEXTURE, MAG_TEXTURE, bake, build_scripts, load_meshes, preview

FINISHES = {
    'GraveGraffiti': ('Grafite Fúnebre', '#e57657', True),
    'ToxicReactor': ('Reator Tóxico', '#cde957', True),
    'EmberFault': ('Fissura Incandescente', '#f79949', False),
}

HEADER = '''#version 330
uniform sampler2D original;
uniform int part;
in vec2 uv;
in vec3 point;
out vec4 color;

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

void main() {
    vec4 base = texture(original, uv);
    float luma = dot(base.rgb, vec3(0.299, 0.587, 0.114));
    vec2 p = vec2(point.y,-point.z);
    float grit = hash(floor(uv*820.0));
    float wear = smoothstep(0.32,0.74,luma);
    float side = part == 3 ? smoothstep(0.002,0.006,abs(point.x)) : smoothstep(0.004,0.012,abs(point.x));
    float edge = smoothstep(0.04,0.16,luma);
    float coat = part == 1 ? 0.45 : 0.96;
'''

PAINT = {
    'GraveGraffiti': '''
    // Printed skull on the receiver, broad brush swipes and worn chalk scratches.
    vec3 soot = vec3(0.087,0.116,0.114);
    vec3 oxide = vec3(0.73,0.11,0.055);
    vec3 bone = vec3(0.92,0.84,0.67);
    float streak = sin(p.x*143.0 + p.y*96.0 + sin(p.y*211.0)*0.55);
    float scrape = sin(p.x*620.0 - p.y*85.0 + sin(p.y*381.0)*0.38);
    float spray = smoothstep(0.31,0.79,streak)*smoothstep(-0.52,0.30,sin(p.x*59.0-p.y*73.0));
    vec3 paint = mix(soot,oxide,spray*(0.65+0.35*grit));
    paint = mix(paint,bone,smoothstep(0.84,0.98,scrape)*smoothstep(0.15,0.75,sin(p.y*177.0+p.x*77.0))*0.73);
    float dragged = sin(p.y*510.0+p.x*64.0+sin(p.x*282.0)*0.54);
    paint = mix(paint,bone,smoothstep(0.88,0.99,dragged)*smoothstep(0.63,0.91,sin(p.x*108.0+p.y*195.0))*0.66);
    vec2 badge = (p-vec2(0.111,0.025))/vec2(0.044,0.029);
    if (part == 3) badge = (p-vec2(0.003,-0.047))/vec2(0.033,0.046);
    float seal = fill(length(badge*vec2(0.96,0.88))-0.92);
    paint = mix(paint,oxide,seal*side*0.88);
    paint = mix(paint,bone,skull(badge)*side*(0.75+0.25*grit));
    vec2 scrawl = (p-vec2(0.21,0.033))*52.0;
    float tally = line(scrawl,vec2(-1.3,-0.63),vec2(-1.19,0.59),0.032);
    for (int i=1; i<5; ++i) {
        float x = -1.3 + float(i)*0.40;
        tally = max(tally,line(scrawl,vec2(x,-0.62),vec2(x+0.13,0.60),0.032));
    }
    tally = max(tally,line(scrawl,vec2(-1.5,-0.46),vec2(0.9,0.50),0.04));
    paint = mix(paint,bone,tally*side*0.75);
    if (part == 0 && p.x > 0.285) coat *= 0.32;
    paint *= 0.79 + luma*0.66;
    coat *= (0.86+grit*0.14)*(1.0-wear*0.37);
    ''',
    'ToxicReactor': '''
    // Lime inserts follow numbered panel groups on the guard, receiver, grip and stock.
    vec3 navy = vec3(0.08,0.07,0.27);
    vec3 violet = vec3(0.32,0.13,0.73);
    vec3 cobalt = vec3(0.13,0.29,0.72);
    vec3 lime = vec3(0.76,1.0,0.09);
    float brushed = sin(p.y*967.0)*0.04;
    float sheen = clamp(0.55 + sin(p.y*111.0+p.x*8.0)*0.19 + luma*0.42,0.0,1.0);
    vec3 paint = mix(navy,mix(violet,cobalt,0.5+0.5*sin(p.x*25.0+p.y*26.0)),sheen+brushed);
    float ribs = box(vec2(fract((p.x-0.158)*135.0)-0.5,(p.y-0.033)*100.0),vec2(0.28,0.62),0.10);
    ribs *= step(0.160,p.x)*(1.0-step(0.262,p.x));
    float accents = max(ribs,box((p-vec2(0.069,0.027))*65.0,vec2(2.43,0.23),0.16));
    accents = max(accents,box((p-vec2(0.113,0.013))*70.0,vec2(0.50,0.77),0.29));
    accents = max(accents,box((p-vec2(0.021,-0.042))*64.0,vec2(0.55,0.94),0.20));
    if (part == 2) {
        vec2 stock = vec2(p.x+p.y*0.38,p.y);
        accents = box(vec2(fract((stock.x+0.132)*138.0)-0.5,(stock.y-0.024)*80.0),vec2(0.28,0.34),0.11);
        accents *= step(-0.148,stock.x)*(1.0-step(-0.068,stock.x));
        accents = max(accents,box((stock-vec2(-0.126,0.007))*77.0,vec2(0.69,0.23),0.14));
    }
    if (part == 3) {
        vec2 cell = vec2((p.x+p.y*0.36-0.001)*73.0,fract((p.y+0.094)*86.0)-0.5);
        accents = box(cell,vec2(0.62,0.32),0.12)*step(-0.091,p.y)*(1.0-step(-0.012,p.y));
    }
    if (part == 1) accents = 0.0;
    float ripple = 0.5+0.5*sin(p.x*310.0+p.y*179.0+sin(p.y*333.0)*1.4);
    paint = mix(paint,mix(lime,vec3(0.98,1.0,0.62),pow(ripple,4.0)*0.85),accents*side);
    if (part == 0 && p.x > 0.282) coat *= 0.20;
    paint *= 0.80 + edge*0.16 + wear*0.20;
    ''',
    'EmberFault': '''
    // Orange contour ribbons across olive plates, with a cracked tan center panel.
    vec3 slate = vec3(0.13,0.17,0.12);
    vec3 olive = vec3(0.29,0.31,0.16);
    vec3 orange = vec3(0.97,0.26,0.045);
    float field = sin(p.x*90.0+sin(p.y*126.0)*1.6) + 0.41*sin(p.x*193.0-p.y*78.0);
    float outer = 1.0-smoothstep(0.17,0.29,abs(field));
    float inner = 1.0-smoothstep(0.03,0.09,abs(field+0.48));
    vec3 paint = mix(slate,olive,smoothstep(-0.51,0.73,field));
    paint = mix(paint,orange,max(outer,inner*0.70));
    vec2 panel = (p-vec2(0.092,0.034))*61.0;
    float plate = box(panel,vec2(1.56,1.53),0.20);
    vec2 f = panel-vec2(-0.10,0.06);
    float theta = atan(f.y,f.x);
    float radius = length(f);
    float fractures = (1.0-smoothstep(0.025,0.100,abs(sin(theta*4.0+sin(radius*5.0)*0.55))*radius));
    fractures *= 1.0-smoothstep(0.98,1.90,radius);
    vec3 sandstone = vec3(0.68,0.49,0.30)*(0.84+0.16*grit);
    float rings = smoothstep(0.32,0.58,sin(radius*17.0+theta*0.7))*0.20;
    sandstone = mix(sandstone,vec3(0.07,0.052,0.038),max(fractures,rings)*0.86);
    sandstone = mix(sandstone,vec3(0.99,0.59,0.19),fill(radius-0.18));
    if (part == 0) paint = mix(paint,sandstone,plate*side);
    if (part == 0 && p.x > 0.280) coat *= 0.37;
    paint *= 0.71+luma*0.82;
    coat *= (0.94+0.06*grit)*(1.0-wear*0.25);
    ''',
}


def create(source):
    ctx = moderngl.create_standalone_context()
    meshes = load_meshes(source, 'weapons/firearms/M4A1.fbx')
    magazines = load_meshes(source, 'weapons/magazines/assault_rifles.fbx')
    base = Image.open(source/'textures'/M4_TEXTURE).convert('RGBA').resize((1024, 1024), Image.Resampling.LANCZOS)
    mag_base = Image.open(source/'textures'/MAG_TEXTURE).convert('RGBA')
    sheet = Image.new('RGB', (1200, 1020), '#13181d')
    draw = ImageDraw.Draw(sheet)
    font = ImageFont.truetype('C:/Windows/Fonts/segoeuib.ttf', 26)
    for row, (finish, (label, tint, has_magazine)) in enumerate(FINISHES.items()):
        shader = HEADER + PAINT[finish] + 'color = vec4(mix(base.rgb, paint, clamp(coat,0.0,1.0)),1.0);\n}'
        body = bake(ctx, base, meshes, paint=shader)
        target = MEDIA/'textures/WSS'/finish
        target.mkdir(parents=True, exist_ok=True)
        body.save(target/'M4A1.png')
        magazine = mag_base
        if has_magazine:
            resized = mag_base.resize((512, 512), Image.Resampling.LANCZOS)
            magazine = bake(ctx, resized, magazines, paint=shader, parts=(None, None, None, MAGAZINE))
            magazine.save(target/f'{MAGAZINE}.png')
        build_scripts(source, finish=finish, painted_magazine=has_magazine)
        icon = preview(ctx, body, meshes, magazines[MAGAZINE], magazine, finish=finish)
        icon.thumbnail((970, 280), Image.Resampling.LANCZOS)
        sheet.paste(icon, ((1200-icon.width)//2, row*340+42), icon)
        draw.text((40, row*340+10), label, fill=tint, font=font)
    sheet.save(MEDIA.parents[1]/'output/M4A1_NovasLendarias.png')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source_media', type=Path, help='GunsOfMarz versioned media directory')
    create(parser.parse_args().source_media)
