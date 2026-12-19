"""Check the Swift shelf descriptor against the actual Metal contour maths.

The two inlets are consecutive wet sides from 812's 20d-shore view. No
device, network or external snapshot is required. This is not a GPU render.
"""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_map_render import symbol

RENDER = Path(__file__).resolve().parents[1] / "Render"
shader = (RENDER / "MapShaders.swift").read_text(encoding="utf8")
shelf = (RENDER / "LakeShelf.swift").read_text(encoding="utf8")


def section(start, end):
    a = shader.index(start)
    return shader[a:shader.index(end, a)]


swift = """
import Foundation
enum Sample {
    typealias Point = SIMD2<Float>
""" + symbol(shelf, "private static func encodeTurn(") + """
    static func measure(_ a: Point, _ b: Point, _ vertex: Point, _ clearance: Float) {
        let left = a - vertex, right = b - vertex
        let l = hypot(left.x,left.y), r = hypot(right.x,right.y)
        let axis = (left/l + right/r) * 0.5
        let packed = encodeTurn(-1,axis:axis,length:min(l,r),clearance:clearance)
        precondition(packed == -encodeTurn(1,axis:axis,length:min(l,r),clearance:clearance))
        precondition(abs(packed) >= 2 && abs(packed) < 4)
        print(packed.bitPattern, vertex.x, vertex.y, axis.x, axis.y, min(l,r))
    }
}
Sample.measure(.init(806.8738,461.1068),.init(815.5951,467.59396),.init(814.69666,457.95142),2.05)
Sample.measure(.init(815.63605,467.6381),.init(805.1209,475.1933),.init(816.0617,473.8865),3.1)
Sample.measure(.init(5,0),.init(0,5),.zero,3)
Sample.measure(.init(0.5,0),.init(0,5),.zero,0.5)
"""

# Clang vector operations mirror the two independent vertex weights. Only
# translate the vector constructors, built-ins and the float bit cast.
vertex = section("if (abs(o.uv.x) > 1.5)", "o.world = float2(rv.position)")
vertex = vertex.replace("as_type<uint>", "bitsOf").replace("float(", "(float)(")
vertex = vertex.replace("float4(float2(rv.position), axis)", "vec4(rv.position, axis)")
vertex = vertex.replace("float2(", "vec2(")
curve = section("static float strandDistance(", "// Water and its ink")
curve = curve.replace("float3(0.0)", "((float3){0,0,0})")
curve = curve.replace("float3(", "vec3(").replace("float2(", "vec2(")
rock = section("static float rockFracture(", "fragment float4 palaceFragment(")
combine = section("float curl = profile.x", "float reach = abs(curl)")
combine = combine.replace("float2(0.0001)", "vec2(0.0001,0.0001)")

probe = r"""
#include <math.h>
#include <stdio.h>
#include <assert.h>
#include <stdint.h>
#include <string.h>
#include <stdbool.h>
#ifdef _WIN32
#define scanf scanf_s
#endif
typedef uint32_t uint;
typedef float float2 __attribute__((ext_vector_type(2)));
typedef float float3 __attribute__((ext_vector_type(3)));
typedef float float4 __attribute__((ext_vector_type(4)));
typedef struct { float2 uv,world,turns,arms; float4 firstBend,secondBend; float scale; } RiverOut;
#define vec2(x,y) ((float2){x,y})
#define vec3(x,y,z) ((float3){x,y,z})
#define vec4(a,b) ((float4){a.x,a.y,b.x,b.y})
#define abs fabsf
#define min fminf
#define max fmaxf
#define clamp(x,a,b) min(b,max(a,x))
float dot(float2 x,float2 y){return x.x*y.x+x.y*y.y;}
float length(float2 x){return sqrtf(dot(x,x));}
float sign(float x){return (x>0)-(x<0);}
float mix(float a,float b,float w){return a+(b-a)*w;}
float2 step(float2 a,float2 b){return vec2(b.x>=a.x,b.y>=a.y);}
float smoothstep(float a,float b,float t){t=clamp((t-a)/(b-a),0,1);return t*t*(3-2*t);}
uint bitsOf(float v){uint u;memcpy(&u,&v,sizeof v);return u;}
RiverOut decode(float code,float2 point,uint id,float scale){
    struct {float scale;} u={scale};
    struct {float2 position;} rv={point};
    RiverOut o={0};o.scale=scale;o.uv.x=code;
""" + vertex + r"""
    return o;
}
""" + curve + rock + r"""
float combineAt(RiverOut in,float2 profile) {
""" + combine + r"""
    return curl;
}
int main(void){
    uint code, rows=0, samples=0;
    float x,y,a,b,len;
    while(scanf("%u%f%f%f%f%f",&code,&x,&y,&a,&b,&len)==6){
        float marker;memcpy(&marker,&code,sizeof marker);
        float2 p=vec2(x,y);
        RiverOut left=decode(marker,p,0,23),right=decode(-marker,p,1,23);
        assert(left.turns.x==-1 && right.turns.y==1);
        assert(left.arms.x==right.arms.y && left.arms.x*1.25f<len/2);
        rows++;
        if(len<1){assert(left.arms.x==0 && strandBend(left,1).y==0);continue;}
        assert(length(left.firstBend.zw-vec2(a,b))<0.012f);
        assert(left.firstBend.x==x && right.secondBend.y==y);
        float arm=left.arms.x;
        float c=length(left.firstBend.zw),s=sqrtf(1-c*c);
        float2 axis=left.firstBend.zw/c,normal=vec2(-axis.y,axis.x);
        assert(arm>=1 && c*arm/2<=0.92f);
        assert(strandBend(decode(marker,p,0,8),1).y==0);
        float h=0.001f;
        for(int j=-100;j<=100;j++){
            float v=arm*s*j/100;
            float u=c*(arm*s+v*v/(arm*s))/(2*s);
            float2 world=p+u*axis+v*normal;
            assert(abs(strandDistance(u,v,c,s,arm))<0.00001f);
            float before=strandDistance(u,v-h,c,s,arm);
            float after=strandDistance(u,v+h,c,s,arm);
            assert(abs((before+after)/h)<0.003f); // no cusp, even on the axis
            for(int k=1;k<=8;k++) {
                RiverOut l=left,r=right;
                float w=k/8.0f;
                l.world=r.world=world;l.uv.x=r.uv.x=0.4f;
                l.arms*=w;r.arms*=w;l.turns*=w;r.turns*=w;
                l.firstBend*=w;r.secondBend*=w;
                float3 one=strandBend(l,1),two=strandBend(r,1);
                assert(one.y>0.76f && abs(one.x)<0.0003f);
                assert(abs(one.x+two.x)<0.00001f && abs(one.z+two.z)<0.00001f);
                samples++;
            }
        }
        // Old diagonal weights must not create a second lip after the arc.
        left.world=p+axis*(1.3f*arm);
        assert(combineAt(left,vec2(-0.75,0))==0);
        assert(strandBend(decode(0,p,0,34),1).y==0);
    }
    assert(rows==4 && samples==4824);
    float low=0,high=0;
    for(int j=0;j<=1024;j++){
        float matrix=j/1024.0f;
        assert(rockFracture(matrix,0.7f,0.5f,0.19f)==0);
        assert(rockFracture(matrix,0.1f,0.5f,0.01f)==0);
        float value=rockFracture(matrix,0.7f,0.5f,1.0f/13);
        low=min(low,value); high=max(high,value);
    }
    assert(low < -0.10f && high > 0.05f && low>=-0.17f && high<=0.124f);
    printf("PASS 1025 erosion samples, resolved fracture %.3f..%.3f, no subpixel detail\n",low,high);
    printf("PASS %u shore samples, two 812 bends, opposite faces, narrow and protected arms\n",samples);
}
"""

with tempfile.TemporaryDirectory(prefix="shore822-") as temp:
    out = Path(temp)
    sf, cf = out / "sample.swift", out / "curve.c"
    sf.write_text(swift, encoding="utf8")
    cf.write_text(probe, encoding="utf8")
    ext = ".exe" if os.name == "nt" else ""
    sample, check = out / ("sample" + ext), out / ("check" + ext)
    subprocess.run(["swiftc", sf, "-o", sample], check=True)
    subprocess.run(["clang", "-std=c11", cf, "-o", check] + ([] if ext else ["-lm"]), check=True)
    subprocess.run([check], input=subprocess.check_output([sample]), check=True)
