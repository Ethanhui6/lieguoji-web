"""Run scalar sections of the terrain shader with clang. This is not a Metal render."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

shader = (Path(__file__).resolve().parents[1] / "Render/MapShaders.swift").read_text(encoding="utf8")


def section(first, end):
    start = shader.index(first)
    return shader[start:shader.index(end, start)]


# A single endpoint of the vector expression. The second is evaluated
# separately, just like the two independent barycentric weights in Metal.
arc = section("float bankDetail = smoothstep", "float curl = profile")
arc = arc.replace("float2", "float").replace("float(0.50)", "0.50").replace("float(0.89)", "0.89")
arc = arc.replace("in.uv.x", "depth").replace("in.turns", "turn").replace("in.scale", "zoom")
gain = section("float nearRock = smoothstep", "float scree = smoothstep").replace("u.scale", "zoom")
bed = section("float bed = alt*", "float foot = nearRock")
shore = section("float shelf = smoothstep(0.14,0.86,bay", "// Adjacent cells")
shore += section("float reach = abs(curl)", "if (tidal) {")
shore = shore.replace("in.uv.x", "depth").replace("in.scale", "zoom")
moon = section("static float3 inMoonlight(", "static half3 inMoonlightHalf")
colors = re.findall(r"float3\(([\d., ]+)\)", moon)
assert len(colors) == 5

probe = r"""
#include <math.h>
#include <assert.h>
#include <stdio.h>
#define abs fabs
#define max fmaxf
#define min fminf
#define fwidth(x) (pixel)
float mix(float a,float b,float k) { return a+k*(b-a); }
float sign(float x) { return (x>0)-(x<0); }
float saturate(float x) { return min(1,max(0,x)); }
float fract(float x) { return x-floorf(x); }
float smoothstep(float a,float b,float x) {
    float t = saturate((x-a)/(b-a));
    return t*t*(3-2*t);
}
float corner(float zoom,float turn,float depth) {
""" + arc + r"""
    return profile;
}
""" + section("static float lakeStrandCoverage", "fragment float4 lakeShelfFragment") + r"""
float strand(float zoom,float depth,float curl,int tidal,int wet) {
    float grain = 0.54, bay = 0.46, steep = 0.37;
    // This path exercises the low-detail and protected shore fallback.
    // check_shore_bends_822.py exercises the measured tangent pairs.
    struct { float x, y; } bend = {0,0};
""" + shore + r"""
    assert(t>=0 && wash>=0 && wash<=1 && focus>=0 && focus<=1);
    if(depth==0) assert(seam==1 && wash==1);
    if(depth==1) assert(wash==0);
    if(tidal) {
""" + section("float tide = smoothstep(-0.27", "half hSand = half(sand);") + r"""
        return tide;
    }
""" + section("float strand = across", "half3 clay = mix").replace("half", "float").replace("float(smoothstep", "(smoothstep") + r"""
    return hWet;
}
float tone(float zoom,float alt,float pixel,float slope,float *opacity) {
    float rise = smoothstep(0.04,0.49,slope), close = smoothstep(8,20,zoom);
    float ridge = 0.58, debris = 0.46, litFace = 0.68, rock = 1.0;
""" + section("float cover = smoothstep(41.0", "if (cover <") + gain + bed + r"""
    *opacity = cover;
    return rock;
}
float moon[5][3] = {""" + ",".join("{" + c + "}" for c in colors) + r"""};
int main(void) {
    float zooms[] = {1.6,4.8,13,17,23,34};
    for(int i=0;i<6;i++) {
        float z = zooms[i], low = 1, high = 1, alpha = 0, reach = 0;
        for(int k=0;k<=1024;k++) {
            float t = k/1024.0f, alt = 60+6*t;
            assert(tone(z,alt,0.42f,0.8f,&alpha)==1); // unresolved
            assert(tone(z,alt,0.02f,0,&alpha)==1); // level ground
            float v = tone(z,alt,0.34f/z,0.74f,&alpha);
            assert(v>=0.679 && v<=1.361 && alpha>=0 && alpha<=1);
            low = min(low,v); high = max(high,v);
            for(int night=0;night<=1;night++) for(int c=0;c<3;c++) {
                float sun = 0.54f*v;
                float color = mix(sun,sun*(moon[1][c]+moon[2][c])+moon[3][c],night);
                assert(color>0 && color<1);
            }
            // No turning on a protected point or midway between capes.
            assert(corner(z,0,t)==0 && corner(z,(1-t)*0.5f,t)==0);
            float u = corner(z,1-t,t);
            assert(u>=0 && u<=1 && u==-corner(z,t-1,t));
            if(0.72f*u>=t) reach=t;
            for(int sea=0;sea<=1;sea++) for(int turn=-1;turn<=1;turn++) {
                float wet = strand(z,t,u*turn,sea,1), dry = strand(z,t,u*turn,sea,0);
                assert(wet>=dry && dry>=0 && wet<=1 && (t!=0 || wet==dry));
                for(int night=0;night<=1;night++) for(int c=0;c<3;c++) {
                    float sun = mix(0.43f,0.67f,wet);
                    float color = mix(sun,sun*(moon[1][c]+moon[2][c])+moon[3][c]+wet*moon[4][c],night);
                    assert(color>0 && color<1);
                }
            }
            for(int j=0;j<=32;j++) {
                float a = corner(z,(1-t)*(j/32.0f),t);
                float b = corner(z,(1-t)*(1-j/32.0f),t);
                assert(a*b==0 && a+b<=1);
            }
        }
        if(z<8) assert(low==1 && high==1 && alpha==0);
        if(z==13) assert(high-low>0.39 && alpha>0.70 && alpha<0.80);
        if(z>16) assert(reach>0.51 && reach<0.60 && high-low>0.59);
        printf("zoom %.1f bed %.3f..%.3f opacity %.3f tidal turn %.3f\n",z,low,high,alpha,reach);
    }
    float old = 0;
    for(int i=0;i<=3400;i++) {
        float z = i*0.01f, opacity;
        tone(z,65,0.02,0.78,&opacity);
        assert(opacity>=old-0.00001 && opacity-old<0.003);
        old = opacity;
    }
    puts("PASS six scales, day and night rock/sea/lake, 3400 zoom steps, paired shore arcs and protected ends");
}
"""
with tempfile.TemporaryDirectory(prefix="terrain812-") as temp:
    c = Path(temp) / "probe.c"
    c.write_text(probe, encoding="utf8")
    binary = c.with_suffix(".exe" if os.name == "nt" else "")
    command = ["clang", "-std=c11", str(c), "-o", str(binary)]
    subprocess.run(command + (["-lm"] if os.name != "nt" else []), check=True)
    subprocess.run([str(binary)], check=True)
