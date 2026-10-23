"""Compile/link PZ shader variants in a hidden Windows OpenGL context."""
import ctypes as C
from ctypes import wintypes as W
from pathlib import Path
import re
import sys

game=Path(sys.argv[1])
mod=Path(__file__).resolve().parents[1]/'42/media/shaders'
user=C.WinDLL('user32'); gdi=C.WinDLL('gdi32'); gl=C.WinDLL('opengl32')
user.CreateWindowExW.restype=W.HWND
user.CreateWindowExW.argtypes=[W.DWORD,W.LPCWSTR,W.LPCWSTR,W.DWORD,C.c_int,C.c_int,C.c_int,C.c_int,W.HWND,W.HMENU,W.HINSTANCE,W.LPVOID]
user.GetDC.restype=W.HDC; user.GetDC.argtypes=[W.HWND]
user.ReleaseDC.argtypes=[W.HWND,W.HDC]; user.DestroyWindow.argtypes=[W.HWND]
gl.wglCreateContext.restype=W.HANDLE; gl.wglCreateContext.argtypes=[W.HDC]
gl.wglMakeCurrent.argtypes=[W.HDC,W.HANDLE]; gl.wglDeleteContext.argtypes=[W.HANDLE]
gl.wglGetProcAddress.restype=C.c_void_p; gl.wglGetProcAddress.argtypes=[C.c_char_p]
class PFD(C.Structure):
    _fields_=[('size',W.WORD),('version',W.WORD),('flags',W.DWORD),('pixelType',C.c_ubyte),('colorBits',C.c_ubyte),('redBits',C.c_ubyte),('redShift',C.c_ubyte),('greenBits',C.c_ubyte),('greenShift',C.c_ubyte),('blueBits',C.c_ubyte),('blueShift',C.c_ubyte),('alphaBits',C.c_ubyte),('alphaShift',C.c_ubyte),('accumBits',C.c_ubyte),('accumRed',C.c_ubyte),('accumGreen',C.c_ubyte),('accumBlue',C.c_ubyte),('accumAlpha',C.c_ubyte),('depthBits',C.c_ubyte),('stencilBits',C.c_ubyte),('aux',C.c_ubyte),('layer',C.c_ubyte),('reserved',C.c_ubyte),('layerMask',W.DWORD),('visibleMask',W.DWORD),('damageMask',W.DWORD)]
gdi.ChoosePixelFormat.argtypes=[W.HDC,C.POINTER(PFD)]; gdi.SetPixelFormat.argtypes=[W.HDC,C.c_int,C.POINTER(PFD)]
def api(name, result, *args):
    address=gl.wglGetProcAddress(name.encode())
    if not address: raise RuntimeError('OpenGL function unavailable: '+name)
    return C.WINFUNCTYPE(result,*args)(address)

window=user.CreateWindowExW(0,'STATIC','RZHW shader validation',0,0,0,1,1,None,None,None,None)
assert window, C.get_last_error()
dc=user.GetDC(window)
pfd=PFD(); pfd.size=C.sizeof(PFD); pfd.version=1; pfd.flags=0x25; pfd.colorBits=24; pfd.alphaBits=8; pfd.depthBits=24
fmt=gdi.ChoosePixelFormat(dc,C.byref(pfd)); assert fmt
assert gdi.SetPixelFormat(dc,fmt,C.byref(pfd))
context=gl.wglCreateContext(dc); assert context
assert gl.wglMakeCurrent(dc,context)
U=C.c_uint; I=C.c_int
create=api('glCreateShader',U,U); source=api('glShaderSource',None,U,I,C.POINTER(C.c_char_p),C.POINTER(I)); compile=api('glCompileShader',None,U)
status=api('glGetShaderiv',None,U,U,C.POINTER(I)); log=api('glGetShaderInfoLog',None,U,I,C.POINTER(I),C.c_char_p)
program=api('glCreateProgram',U); attach=api('glAttachShader',None,U,U); link=api('glLinkProgram',None,U)
pstatus=api('glGetProgramiv',None,U,U,C.POINTER(I)); plog=api('glGetProgramInfoLog',None,U,I,C.POINTER(I),C.c_char_p)
delete=api('glDeleteShader',None,U); pdelete=api('glDeleteProgram',None,U)
def preprocess(path, seen=None):
    seen=set() if seen is None else seen
    text=path.read_text()
    def include(match):
        name=match[1]
        if '/' not in name and path.parent.name == 'util': name='util/'+name
        if name in seen: return ''
        seen.add(name)
        contents=preprocess(game/'shaders'/(name+'.glsl'),seen)
        return re.sub(r'^#version[^\n]*','',contents,flags=re.M)
    return re.sub(r'^\s*#include\s+"([^"]+)"',include,text,flags=re.M)
def shader(path,stage):
    code=preprocess(path).encode(); pointer=C.c_char_p(code)
    handle=create(stage); source(handle,1,C.byref(pointer),None); compile(handle)
    ok=I(); status(handle,0x8B81,C.byref(ok))
    if not ok.value:
        message=C.create_string_buffer(8192); log(handle,8192,None,message)
        raise RuntimeError(path.name+': '+message.value.decode())
    return handle
try:
    for static,instanced in ((False,False),(True,False),(False,True),(True,True)):
        suffix=('_static' if static else '')+('_instanced' if instanced else '')
        v=shader(mod/('RZHW_PumpkinGlow'+suffix+'.vert'),0x8B31)
        f=shader(mod/('RZHW_PumpkinGlow'+('_instanced' if instanced else '')+'.frag'),0x8B30)
        p=program(); attach(p,v); attach(p,f); link(p)
        ok=I(); pstatus(p,0x8B82,C.byref(ok))
        if not ok.value:
            message=C.create_string_buffer(8192); plog(p,8192,None,message)
            raise RuntimeError(suffix+': '+message.value.decode())
        pdelete(p); delete(v); delete(f)
        print('PASS: OpenGL compiled and linked pumpkin glow'+(suffix or ' (skinned)'))
finally:
    gl.wglMakeCurrent(None,None); gl.wglDeleteContext(context)
    user.ReleaseDC(window,dc); user.DestroyWindow(window)
