"""Convert vanilla pumpkin geometry to the same static .x convention as PZ hats."""
import re
import math
import struct
import sys
import zlib
from pathlib import Path


def read_fbx(file):
    data = Path(file).read_bytes()
    version = struct.unpack_from('<I', data, 23)[0]
    fmt, header = ('<QQQB', 25) if version >= 7500 else ('<IIIB', 13)

    def node(offset):
        end, count, length, nlen = struct.unpack_from(fmt, data, offset)
        if not end:
            return None, offset + header
        pos = offset + header
        name = data[pos:pos+nlen].decode()
        pos += nlen
        props = []
        for _ in range(count):
            kind = chr(data[pos]); pos += 1
            if kind in 'YCFDIL':
                code = {'Y':'h', 'C':'?', 'F':'f', 'D':'d', 'I':'i', 'L':'q'}[kind]
                value = struct.unpack_from('<'+code, data, pos)[0]
                pos += struct.calcsize(code)
            elif kind in 'fdilbc':
                size, encoding, packed = struct.unpack_from('<III', data, pos); pos += 12
                raw = data[pos:pos+packed]; pos += packed
                if encoding: raw = zlib.decompress(raw)
                code = {'f':'f', 'd':'d', 'i':'i', 'l':'q', 'b':'b', 'c':'b'}[kind]
                value = list(struct.unpack('<'+str(size)+code, raw))
            elif kind in 'SR':
                size = struct.unpack_from('<I', data, pos)[0]; pos += 4
                value = data[pos:pos+size]; pos += size
            else:
                raise ValueError(kind)
            props.append(value)
        children = []
        while pos < end:
            child, pos = node(pos)
            if child is None: break
            children.append(child)
        return (name, props, children), end

    nodes, pos = [], 27
    while pos < len(data):
        entry, pos = node(pos)
        if entry is None: break
        nodes.append(entry)
    return nodes


def walk(nodes):
    for n in nodes:
        yield n
        yield from walk(n[2])


def child(n, name):
    return next(c for c in n[2] if c[0] == name)


def bounds(v):
    return [(round(min(p[i] for p in v), 5), round(max(p[i] for p in v), 5)) for i in range(3)]


def main():
    game = Path(sys.argv[1])
    nodes = read_fbx(game / 'models_X/WorldItems/Pumpkin.fbx')
    geo = next(n for n in walk(nodes) if n[0] == 'Geometry')
    raw = child(geo, 'Vertices')[1][0]
    vertices = [raw[i:i+3] for i in range(0, len(raw), 3)]
    print('Source pumpkin bounds:', bounds(vertices))
    for n in walk(nodes):
        if n[0] == 'P' and n[1][0] in (b'UpAxis', b'FrontAxis', b'CoordAxis', b'Lcl Rotation', b'Lcl Scaling'):
            print(n[1])
    for name in ['M_Mask', 'M_SpiffoHead', 'F_SpiffoHead', 'M_WitchesHat']:
        text = (game / f'models_X/Static/Clothes/{name}.x').read_text()
        match = re.search(r'Mesh '+name+r'\s*{\s*(\d+);', text)
        points = [list(map(float, v)) for v in re.findall(r'([-\d.]+);([-\d.]+);([-\d.]+);', text[match.end():])[:int(match[1])]]
        print(name, bounds(points))
        face_text = text[match.end():].split('MeshNormals')[0]
        first_face = re.search(r'3;(\d+),(\d+),(\d+);', face_text)
        normal_text = text.split('MeshNormals')[1]
        normal_values = [list(map(float,n)) for n in re.findall(r'([-\d.]+);([-\d.]+);([-\d.]+);', normal_text)]
        first_normal_face = re.search(r'3;(\d+),(\d+),(\d+);', normal_text)
        first_normal = normal_values[int(first_normal_face[1])]
        a,b,c = [points[int(i)] for i in first_face.groups()]
        u,v = [[p[i]-a[i] for i in range(3)] for p in (b,c)]
        cross = [u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]
        print('Vanilla winding vs normal:', sum(cross[i]*first_normal[i] for i in range(3)))
    uv_layer = child(geo, 'LayerElementUV')
    uvs = child(uv_layer, 'UV')[1][0]
    uv_index = child(uv_layer, 'UVIndex')[1][0]
    indices = child(geo, 'PolygonVertexIndex')[1][0]
    face_points = [vertices[-idx-1 if idx < 0 else idx] for k, idx in enumerate(indices)
                   if .06 < uvs[2*uv_index[k]] < .30 and .3 < uvs[2*uv_index[k]+1] < .7]
    print('Face UV patch centroid:', [sum(p[a] for p in face_points)/len(face_points) for a in range(3)])
    print('UV mapping:', [(n[0], n[1] if n[0] not in ('UV', 'UVIndex') else len(n[1][0])) for n in uv_layer[2]])
    if '--inspect' in sys.argv: return
    # Vanilla head attachments: X is up, Y is lateral, +Z is the face.
    # Pumpkin's stem is +Z and its face UV patch is on -Y.
    scale = .27 / (max(p[0] for p in vertices)-min(p[0] for p in vertices))
    converted = [(p[2]*scale-.025, -p[0]*scale, -p[1]*scale) for p in vertices]
    points, texcoords, faces = [], [], []
    polygon = []
    for corner, index in enumerate(indices):
        vertex = -index-1 if index < 0 else index
        polygon.append(len(points))
        points.append(converted[vertex])
        uv = uv_index[corner]
        texcoords.append((uvs[2*uv], 1-uvs[2*uv+1]))
        if index < 0:
            for j in range(1,len(polygon)-1):
                # The axis permutation preserves handedness. Keep FBX winding;
                # reversing it makes PZ cull the outside of the pumpkin.
                faces.append((polygon[0], polygon[j], polygon[j+1]))
            polygon = []
    normals_layer = child(geo, 'LayerElementNormal')
    raw_normals = child(normals_layer, 'Normals')[1][0]
    mapping = child(normals_layer, 'MappingInformationType')[1][0]
    reference = child(normals_layer, 'ReferenceInformationType')[1][0]
    assert mapping == b'ByPolygonVertex' and reference == b'Direct'
    normals = [(raw_normals[i+2], -raw_normals[i], -raw_normals[i+1]) for i in range(0,len(raw_normals),3)]
    assert len(normals) == len(points)
    for face in faces:
        a,b,c = [points[i] for i in face]
        u,v = [[p[i]-a[i] for i in range(3)] for p in (b,c)]
        cross = (u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0])
        average_normal = [sum(normals[j][i] for j in face) for i in range(3)]
        assert sum(cross[i]*average_normal[i] for i in range(3)) > 0, 'Inward-facing triangle'
    print('PASS: all', len(faces), 'triangles wind toward their outward normals')
    def vectors(values):
        return ',\n'.join(';'.join(f'{a:.8f}' for a in p)+';' for p in values)+';\n'
    def triangles():
        return ',\n'.join('3;' + ','.join(map(str,f))+';' for f in faces)+';\n'
    # Assimp's .x reader expects real-valued matrix tokens, like vanilla exports.
    matrix = ','.join(f'{float(i in (0,5,10,15)):.6f}' for i in range(16))
    text = 'xof 0303txt 0032\nFrame RZHW_PumpkinHead {\nFrameTransformMatrix {\n'+matrix+';;\n}\n'
    text += f'Mesh RZHW_PumpkinHead {{\n{len(points)};\n'+vectors(points)
    text += f'{len(faces)};\n'+triangles()
    text += f'MeshNormals {{\n{len(normals)};\n'+vectors(normals)+f'{len(faces)};\n'+triangles()+'}\n'
    text += f'MeshTextureCoords {{\n{len(texcoords)};\n'+vectors(texcoords)+'}\n}\n}\n'
    output = Path(__file__).resolve().parents[1] / '42/media/models_X/Static/Clothes/RZHW_PumpkinHead_HeadAligned.x'
    output.write_text(text)
    assert all(math.isfinite(a) for p in points for a in p)
    assert abs(min(p[0] for p in points) + .025) < 1e-6
    assert max(p[0] for p, source in zip(converted,vertices) if source[2] > 14) > .20  # stem points up
    centroid = [sum(p[a] for p in face_points)/len(face_points) for a in range(3)]
    assert -centroid[1]*scale > .07  # face points forward
    print('Wrote', output.name, len(points), 'vertices,',len(faces),'triangles; head-local bounds:', bounds(points))


if __name__ == '__main__': main()
