"""Extend the M4A1 finishes to the other GunsOfMarz models and UV layouts."""
import argparse
from pathlib import Path

from build_camos import build
from build_legendary import bake, render_icons
from build_m4a1_blueprints import FINISHES as M4_FINISHES, HEADER

FINISHES = {
    'GraveGraffiti': ('gravegraffiti', (0.90, 0.46, 0.34), M4_FINISHES['GraveGraffiti'][0], 'Grave Graffiti'),
    'ToxicReactor': ('toxicreactor', (0.80, 0.91, 0.34), M4_FINISHES['ToxicReactor'][0], 'Toxic Reactor'),
    'EmberFault': ('emberfault', (0.97, 0.60, 0.29), M4_FINISHES['EmberFault'][0], 'Ember Fault'),
}

# Use the same drawing primitives as the M4A1, in normalized atlas coordinates.
PRIMITIVES = HEADER[HEADER.index('float hash'):HEADER.index('void main()')]

PATTERNS = {
    'GraveGraffiti': '''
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
    ''',
    'ToxicReactor': '''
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
    ''',
    'EmberFault': '''
    float flow = sin(uv.x*32.0 + sin(uv.y*27.0)*1.45) + 0.43*sin(uv.x*62.0-uv.y*24.0);
    float ribbon = 1.0-smoothstep(0.14,0.29,abs(flow));
    float rim = 1.0-smoothstep(0.025,0.081,abs(flow+0.46));
    vec3 paint = mix(vec3(0.12,0.16,0.11),vec3(0.31,0.34,0.17),smoothstep(-0.67,0.79,flow));
    paint = mix(paint,vec3(0.98,0.29,0.045),max(ribbon,0.72*rim));
    vec2 mark = fract(uv*5.0)-0.5;
    vec2 p = mark*4.1;
    float theta = atan(p.y,p.x);
    float radius = length(p);
    float rock = fill(radius-0.73 + sin(theta*7.0)*0.09 + sin(theta*11.0)*0.04);
    float cracks = 1.0-smoothstep(0.018,0.078,abs(sin(theta*4.0+sin(radius*14.0)*0.75))*radius);
    vec3 clay = mix(vec3(0.67,0.48,0.29)*(0.81+0.19*grain),vec3(0.08,0.062,0.044),cracks*0.89);
    clay = mix(clay,vec3(1.0,0.55,0.15),fill(radius-0.105));
    paint = mix(paint,clay,rock*(0.73+0.27*grain));
    ''',
}


def shader_source(finish):
    return PRIMITIVES + '''
vec3 wssLegendary(vec3 base, vec2 uv) {
    float luma = dot(base,vec3(0.299,0.587,0.114));
    float grain = hash(floor(uv*750.0));
''' + PATTERNS[finish] + '''
    float coverage = smoothstep(0.014,0.11,luma);
    float wear = smoothstep(0.52,0.95,luma);
    paint *= (0.75+luma*0.62)*(0.88+0.12*grain);
    return clamp(mix(base,paint,coverage*(0.96-wear*0.30)),0.0,1.0);
}
'''


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source_media', type=Path)
    args = parser.parse_args()
    m4_models = ('M4A1_DeadStatic', 'PunkPart_M4A1_BOLT_DeadStatic', 'PunkParts_M4A1_DeadStatic')
    build(finishes=FINISHES, paint=shader_source, prefix='blueprint', exclude=m4_models)
    bake(args.source_media, finishes=FINISHES, shader_source=shader_source, script_pattern='WSS_blueprint_*.txt')
    render_icons(args.source_media, finishes=FINISHES, preview='lendarias-outras-armas.png')
