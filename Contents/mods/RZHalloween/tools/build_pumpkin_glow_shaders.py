"""Keep B42's model rendering conventions, adding emission only to the carved face."""
from pathlib import Path
import sys

game = Path(sys.argv[1])
destination = Path(__file__).resolve().parents[1] / '42/media/shaders'
destination.mkdir(parents=True, exist_ok=True)
mask = '''
    // The vanilla jack-o-lantern atlas puts the carved face in its left strip.
    // Yellow cutouts have more green than the orange rind; don't light the skin.
    float faceRegion = (1.0 - step(0.34, texCoords.x))
        * step(0.25, texCoords.y) * (1.0 - step(0.75, texCoords.y));
    float yellowRatio = texSample.g / max(texSample.r, 0.001);
    float candleMask = faceRegion * smoothstep(0.70, 0.82, yellowRatio)
        * smoothstep(0.40, 0.65, texSample.r);
    vec3 candleColour = vec3(1.0, 0.52, 0.075) * (0.7 + 0.3 * texSample.r);
'''
for suffix in ('.vert', '_static.vert', '_instanced.vert', '_static_instanced.vert', '.frag', '_instanced.frag'):
    text = (game / ('shaders/basicEffect' + suffix)).read_text()
    if suffix == '.frag':
        target = '\tgl_FragColor = fragCol;'
        assert target in text
        text = text.replace(target, mask + '\n    fragCol.rgb = mix(fragCol.rgb, Alpha * candleColour, candleMask);\n' + target)
    elif suffix == '_instanced.frag':
        target = '\tcolour = vec4(col * vertColour, texSample.w) * inst.Alpha;'
        assert target in text
        text = text.replace(target, mask + '\n    col = mix(col * vertColour, candleColour, candleMask);\n\tcolour = vec4(col, texSample.w) * inst.Alpha;')
    (destination / ('RZHW_PumpkinGlow' + suffix)).write_text(text)
print('Built 6 pumpkin shader variants (static/skinned, normal/instanced).')
