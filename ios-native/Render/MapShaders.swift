import Foundation

/// v20.0.0（M1-04）从 `MapRenderer.swift` 拆出的全套 Metal 地图着色器源码（与 `MapRenderer` 共享扩展命名空间）。
extension MapRenderer {
    static let shaders = """
    #include <metal_stdlib>
    using namespace metal;
    struct Uniforms {
        float2 viewport;
        float2 center;
        float scale;
        float halfWidth;
        float alpha;
        float time;
        float lighting;
        float mapWidth;
        float mapHeight;
        float pad;
        float iconZoom;
        float pad2;
        float pad3;
        float seaDepthBias;
        float4 landTint;
        float4 seaTint;
        float4 seasonWeights;
        float4 fxParams;
        float4 fxParams2;
        float4 cameraBasis;
        float4 weatherState;
        float2 snowState;
        float lightGrain;
    };
    struct QuadUniforms { float2 origin; float2 size; };
    struct ColorOut { float4 position [[position]]; float4 color; };
    struct LandOut { float4 position [[position]]; float4 color; float2 world; float scale; };
    struct FlatOut { float4 position [[position]]; };
    struct QuadOut { float4 position [[position]]; float2 uv; };
    struct SeaOut { float4 position [[position]]; float2 uv; float2 world; float scale; float2 slope; };
    struct ScrollRingOut { float4 position [[position]]; float2 world; float2 screenUV; };

    static float2 groundDelta(float2 d, constant Uniforms& u) {
        float4 b = u.cameraBasis;
        return float2(b.x*d.x - b.y*d.y, (b.y*d.x + b.x*d.y)*b.z);
    }
    static float4 clip(float2 world, constant Uniforms& u, float2 offset) {
        float2 s = groundDelta(world - u.center, u) * u.scale + u.viewport * 0.5 + offset;
        return float4(s.x / u.viewport.x * 2.0 - 1.0, 1.0 - s.y / u.viewport.y * 2.0, 0.0, 1.0);
    }
    // landTint.w carries the same eased lamp level as the city instances.
    // Shade only map materials. Text, standards, selections and the scroll
    // stay legible. No night pass, additional textures or screen overlay.
    static float3 inMoonlight(float3 rgb, float dusk, float water) {
        if (dusk <= 0.0) return rgb;
        float luma = dot(rgb, float3(0.299, 0.587, 0.114));
        float3 night = rgb * float3(0.18, 0.26, 0.37)
                     + luma * float3(0.074, 0.134, 0.205)
                     + float3(0.012, 0.032, 0.071);
        night += water * float3(0.005, 0.034, 0.060);
        return mix(rgb, night, dusk);
    }
    static half3 inMoonlightHalf(half3 rgb, half dusk, half water) {
        if (dusk <= 0.0h) return rgb;
        half luma = dot(rgb, half3(0.299h, 0.587h, 0.114h));
        half3 night = rgb * half3(0.18h, 0.26h, 0.37h)
                    + luma * half3(0.074h, 0.134h, 0.205h)
                    + half3(0.012h, 0.032h, 0.071h);
        night += water * half3(0.005h, 0.034h, 0.060h);
        return mix(rgb, night, dusk);
    }
    // All materials sample the same immutable map-space field. Dry pixels
    // do not become rainy when a storm in another province is visible.
    static float4 localWeather(float2 world, constant Uniforms& u, texture2d<float> field) {
        if (u.weatherState.x < 0.5) return float4(0.0);
        constexpr sampler wSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        float4 weather = field.sample(wSampler, world / float2(u.mapWidth, u.mapHeight), level(0.0));
        weather.a = (weather.a * 255.0 - 128.0) / 127.0;
        // Keep rain and snow fronts soft, but never render two full storms
        // on top of one another. Preserve total intensity near the divide.
        float snowSide = smoothstep(-0.14, 0.14, weather.r - weather.b);
        float mixed = min(weather.r, weather.b);
        weather.r -= mixed * (1.0 - snowSide);
        weather.b -= mixed * snowSide;
        weather.g *= 1.0 - max(weather.r, weather.b);
        return weather;
    }

    // Only terrain reads the old snowfall. This never contributes to falling
    // flakes, storm shadows, buildings, the weather field or simulation.
    static float meltingSnow(float2 world, float height, float shade,
                             constant Uniforms& u, texture2d<float> drifts) {
        if (u.snowState.x < 0.0) return 0.0;
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 pack = drifts.sample(s,world/float2(u.mapWidth,u.mapHeight),level(0.0)).rg;
        float days = u.snowState.y - pack.g*255.0 + u.snowState.x;
        float duration = u.snowState.y * (0.34 + 0.38*saturate(height) + 0.28*saturate(shade));
        return pack.r * (1.0-smoothstep(0.0,duration,days));
    }

    static float weatherShadow(float2 world, float4 weather, constant Uniforms& u) {
        if (u.fxParams.z < 0.5 || u.lighting < 0.01) return 0.0;
        float2 swept = world - float2(-1.8, 0.75) * u.weatherState.z;
        float broad = sin(dot(swept, float2(0.018, 0.009)));
        float fine = sin(dot(swept, float2(0.037, -0.022)) + broad);
        float storm = max(weather.r, weather.b);
        float edge = smoothstep(-0.18, 0.87, broad * 0.62 + fine * 0.38 + storm * 0.45);
        return (edge * (0.048 + 0.050 * storm) + storm * 0.028) * u.lighting;
    }
    struct PalaceIn { float4 site; float4 paint; };
    struct WeatherPalaceOut {
        float4 position [[position]];
        float4 color;
        float3 place;
        float3 finish;
    };
    struct PalacePlacement { float4 scene; float4 basis; float4 offset; };
    static float ridgeHeight(float4 a, float close, constant Uniforms& u) {
        float z = a.z * close * min(1.32,u.fxParams.x);
        if (u.fxParams2.z > 0.5 && u.scale > 13.0) {
            // Shared vertices get the same lift whichever tile draws them.
            // Leave the foot of the slope and the lowest passes in place.
            float ledge = smoothstep(13.0, 27.0, u.scale) * smoothstep(0.7, 2.8, a.z);
            float spine = sin(dot(a.xy, float2(0.71, 1.26)) + a.w * 0.12);
            float ribs = sin(dot(a.xy, float2(2.45, -0.81)) + spine * 1.4);
            z *= 1.0 + (spine * 0.042 + ribs * 0.024) * ledge;
        }
        return z;
    }
    vertex WeatherPalaceOut palaceVertex(uint id [[vertex_id]], const device PalaceIn* v [[buffer(0)]],
                              constant Uniforms& u [[buffer(2)]], constant PalacePlacement* placements [[buffer(3)]],
                                    uint instance [[instance_id]]) {
        float4 scene = placements[instance].scene;
        float4 turn = placements[instance].basis;
        float4 offset = placements[instance].offset;
        WeatherPalaceOut o;
        float4 a = v[id].site;
        if (offset.w == 0.75) {
            // Each terrace uses the three original ridge vertices. The tiny
            // depth bias breaks ties only, it never moves a point on screen.
            float z = offset.z > 0.5 ? ridgeHeight(a,smoothstep(8.0,20.0,u.scale),u) : 0.0;
            o.position = clip(a.xy,u,float2(0.0,-z*u.cameraBasis.w*u.scale));
            o.position.z = 0.07505 + z*0.041;
            o.place = float3(a.xy,z);
            o.color = v[id].paint;
            o.finish = float3(0.0,0.0,-2.0);
            return o;
        }
        if (offset.w == 0.5) {
            float close = smoothstep(8.0,20.0,u.scale);
            float z = ridgeHeight(a,close,u);
            o.position = clip(a.xy,u,float2(0.0,-z*u.cameraBasis.w*u.scale));
            o.position.z = 0.075 + z*0.041;
            o.place = float3(a.xy,z);
            o.color = v[id].paint;
            o.finish = float3(a.w,close,-1.0);
            return o;
        }
        if (offset.w < -0.5) {
            // The stored position and separation are shared with the selected unit.
            // Preserve scale, heading and RGB dye independently as the camera turns.
            float presence = smoothstep(11.0, 17.0, u.scale);
            float px = scene.w * u.iconZoom;
            float factor = px * offset.z / max(u.scale, 0.001);
            float3 loc = a.xyz * factor;
            loc.xy = float2(loc.x*turn.x - loc.y*turn.y, loc.x*turn.y + loc.y*turn.x);
            bool mooring = offset.w < -1.5;
            float2 anchor = scene.xy + (mooring ? offset.xy * smoothstep(13.0, 23.0, u.scale) : float2(0.0));
            float2 shift = mooring ? float2(0.0) : offset.xy*px;
            o.position = clip(anchor + loc.xy, u, shift + float2(0.0,-loc.z*u.cameraBasis.w*u.scale));
            o.position.z = 0.67 + min(0.29,loc.z*0.051);
            if (a.w == -8.0) {
                o.position.z = 0.669;
                o.place = float3(anchor + loc.xy, 0.0);
                o.color = float4(v[id].paint.xy, 0.0, presence);
                o.finish = float3(0.0, -8.0, 0.0);
                return o;
            }
            float4 pigment = v[id].paint;
            float3 livery = saturate(float3(turn.z,turn.w,scene.z)*0.86+0.135);
            float3 day = mix(pigment.xyz, livery*(0.57 + pigment.y*0.55), saturate(-pigment.w));
            float night = saturate(u.landTint.w);
            float3 lamps = a.w*night*float3(0.96,0.55,0.15);
            o.color = float4(day * mix(float3(1.0),float3(0.53,0.62,0.77),night) + lamps, presence);
            o.place = float3(anchor + loc.xy, loc.z);
            o.finish = float3(a.z,offset.w == -0.75 ? -9.0 : a.w,night);
            return o;
        }
        // Quarter turns in the two north courtyards. Rotate roofs, walls,
        // lintels and trim together but leave the shared street in place.
        if (offset.w > 1.5 && a.y < -0.20 && abs(a.x) > 0.20 &&
            (v[id].paint.w < 0.5 || a.z < 0.0065 || a.z > 0.013)) {
            bool west = a.x < 0.0;
            if ((west && offset.w != 3.0) || (!west && offset.w != 2.0)) {
                a.xy = float2(west ? a.y : -a.y, abs(a.x) - 2.80);
            }
        }
        float4 b = u.cameraBasis;
        float3 point = a.xyz * scene.w;
        point.x *= turn.z;
        bool onRidge = offset.w == -0.375;
        point.y *= onRidge ? 1.0 : offset.z;
        point.xy = float2(point.x * turn.x - point.y * turn.y, point.x * turn.y + point.y * turn.x);
        if (onRidge) {
            // Attach to the same world vertex at every zoom and relief setting.
            // Sink the lower rim just below the tangent to bury the base seam.
            float lift = ridgeHeight(float4(scene.xy,offset.z,turn.w),smoothstep(8.0,20.0,u.scale),u);
            point.z += lift + dot(offset.xy,point.xy)*(lift/max(0.001,offset.z)) - 0.025*scene.w;
        } else {
            point.z *= turn.w;
        }
        if (offset.w >= 1.0) {
            // Apply the ground slope in map space after the building is rotated.
            point.z += dot(offset.xy, point.xy);
        } else if (!onRidge) {
            point.xy += offset.xy;
        }
        o.position = clip(scene.xy + point.xy, u, float2(0.0, -point.z * b.w * u.scale));
        // Along a single orthographic ray, view depth increases with elevation
        // (pitch is always below 90 degrees). Use the same origin for every
        // city so neighbouring roofs can overlap without reversing the depth.
        o.position.z = onRidge ? 0.075 + point.z*0.041 : 0.45 + point.z * 0.055;
        if (a.w == -7.0) {
            // A continuous edge weight, independent of camera pitch and instance growth.
            o.place = float3(scene.xy + point.xy, point.z);
            o.color = float4(v[id].paint.rgb * u.landTint.rgb, a.z);
            o.finish = float3(0.0, -7.0, 0.0);
            return o;
        }
        // In the optional night preview each district lights in order.
        // Keep a stable lag relative to the city, not the camera or owner.
        float dusk = saturate(u.landTint.w);
        float district = fract(dot(scene.xy, float2(0.037,0.079)));
        float shift = clamp(0.11 + district * 0.12 + 0.06 * abs(a.x) + 0.05 * (3.6 - a.y), 0.08, 0.79);
        float lights = smoothstep(shift, shift + 0.17, dusk);
        float3 day = v[id].paint.xyz;
        float3 evening = day * float3(0.32,0.46,0.66) + float3(0.012,0.022,0.039);
        float3 glow = lights * a.w * float3(1.02,0.61,0.22);
        float3 bounce = float3(0.14,0.065,0.02) * lights * v[id].paint.w * max(0.0, 1.0 - abs(a.x)*0.5);
        o.color = float4(mix(day, evening, dusk) + glow + bounce, 1.0);
        o.place = float3(scene.xy + point.xy, point.z);
        o.finish = float3(a.z,a.w,dusk);
        return o;
    }
    static float vnoise(float2 p);
    static float fbm2(float2 p);
    // Preserve the first octave and the expected mean of the finer one.
    static float surfaceGrain(float2 p, float light) {
        if (light > 0.5) return vnoise(p) * 0.65 + 0.175;
        return fbm2(p);
    }
    // Scale soldiers in both detail paths with one light model. Cloth and
    // metal need ground occlusion and sky light, never masonry or glazed tiles.
    static float4 fieldCloth(float4 albedo, float z, float3 normal, float gloss, float night,
                             float light, float shelter, float4 weather, float moisture) {
        float diffuse = saturate(dot(normal,float3(-0.62,-0.58,0.53))*0.5+0.5);
        float3 sun = mix(float3(0.76,0.81,0.89),float3(1.15,1.09,1.0),diffuse);
        float3 dye = albedo.rgb * mix(float3(1.0),sun,light*(1.0-0.64*night));
        dye += float3(0.10,0.09,0.07)*gloss*smoothstep(0.87,1.0,diffuse)*light*(1.0-night);
        dye *= (1.0-shelter)*(1.0-0.09*weather.b*moisture);
        dye *= mix(0.71,1.0,smoothstep(0.0,0.19,z));
        return float4(saturate(dye),albedo.a);
    }
    // Cross fractures cut the exposed ledges, with a narrow sunlit edge and
    // a cooler recess. Reuse the terrain's world-locked grains in both paths.
    static float rockFracture(float matrix, float erosion, float light, float pixel) {
        float cut = matrix + (erosion-0.5)*0.24 - 0.49;
        float cleft = 1.0-smoothstep(0.004,0.019+0.22*pixel,abs(cut));
        float bevel = 1.0-smoothstep(0.006,0.032+0.17*pixel,abs(cut-0.044));
        float broken = smoothstep(0.24,0.61,erosion)*(1.0-smoothstep(0.045,0.17,pixel));
        return broken*((0.052+0.072*light)*bevel-(0.17-0.04*light)*cleft);
    }
    fragment float4 palaceFragment(WeatherPalaceOut in [[stage_in]], constant Uniforms& u [[buffer(2)]],
                                   texture2d<float> field [[texture(7)]], texture2d<float> drifts [[texture(10)]]) {
        if (in.finish.z < -1.5) {
            // Contour-space coordinates stay continuous across every triangle
            // of the support. The screen footprint controls detail, never size.
            float2 uv = in.color.xy;
            float soil = in.color.z, reach = in.color.w;
            float2 pixel = max(fwidth(uv),float2(0.0001));
            // Preserve the underlying map at every margin. The surveyed disk
            // fits on this same dry support, including its irregular grass lip.
            float radius2 = dot(uv,uv);
            bool feed = reach > 0.0 && u.scale > 12.5 && uv.y > 0.0 && abs(uv.x) < 0.39;
            if (radius2 >= 2.0736 && !feed) discard_fragment();
            float aa = 0.55*max(pixel.x,pixel.y);
            float farInk = smoothstep(1.8,4.6,u.scale);
            float middle = smoothstep(4.5,12.5,u.scale);
            float nearInk = smoothstep(12.5,25.0,u.scale);
            float bend = soil-0.5;
            // The two neighbouring bands taper in opposite directions. Their
            // banks follow the contour, with separate ends and grass breaks.
            float x = uv.x + (0.09+0.23*bend)*uv.y + 0.09*uv.y*uv.y;
            float y = uv.y - (0.12+0.30*bend)*uv.x*uv.x + 0.14*bend*uv.x;
            float lower = y + 0.20 - 0.20*bend - 0.105*x;
            float upper = y - 0.24 - 0.23*bend + 0.096*x;
            float feather = max(aa,0.011);
            float lo = 1.0-smoothstep(-0.063,0.063,lower);
            float hi = smoothstep(-0.063,0.063,upper);
            float left = 1.07 - lo*(0.43+0.36*bend) - hi*(0.14-0.16*bend);
            float right = 0.89 - hi*(0.35-0.39*bend) + lo*(0.13+0.14*bend);
            float side = min(x+left,right-x) - 0.16*y*y;
            float head = min(y+0.65+0.12*x,0.72-y-0.18*x*x+0.11*x);
            float rim = min(side,head)-0.32*max(0.0,0.24-abs(side-head));
            float tuft = middle*(vnoise(in.place.xy*4.65)-0.5);
            float fray = rim + 0.18*tuft;
            float outer = 1.0-smoothstep(1.02,2.0736,radius2);
            float bed = outer*smoothstep(-0.115-aa,0.106+aa,fray);
            float verge = outer*smoothstep(-0.50-aa,0.12,fray+0.15*tuft);
            float crossBank = x - 0.46*bend + 0.17*y + lo*(0.39+0.38*bend) - hi*(0.29-0.27*bend);
            float3 breaks = smoothstep(float3(0.12),float3(0.27),fract(soil*float3(3.79,7.31,5.47)));
            float division = dot(breaks,float3(lo,1.0-lo-hi,hi));
            float across = division*(smoothstep(-feather,feather,crossBank)-0.5);
            float cut = abs(crossBank) + 1.0-division;
            float edge = min(min(abs(lower),abs(upper)),cut);
            // Narrow low banks and a porous, irregular transition to the
            // actual land colour; no solid silhouette or uniform border.
            float seam = middle*(1.0-smoothstep(0.018,0.095+aa,edge));
            float coverage = (bed*0.72 + verge*0.28)*(1.0-0.24*seam);
            float ditch = 0.0, silt = 0.0;
            if (feed) {
                // Same curved centre line surveyed by LandscapePlots. Enter
                // the outer terrace on its shared bank, not through the beds.
                float t = saturate(uv.y/reach);
                float steer = (soil < 0.5 ? -1.0 : 1.0)*(0.24+0.12*abs(bend));
                float axis = steer*(4.0*t*(1.0-t))*(1.40-3.25*t);
                float channel = abs(uv.x-axis);
                float flow = nearInk*smoothstep(0.13,0.32,uv.y);
                float soft = max(0.004,0.55*pixel.x);
                float width = mix(0.0085,0.018,t);
                ditch = flow*saturate((width+soft-channel)/(2.0*soft))*min(1.0,width/soft);
                silt = flow*(1.0-smoothstep(0.018,0.105+0.03*tuft,channel));
                coverage = max(coverage,0.59*silt + 0.32*ditch);
            }
            if (coverage*farInk < 0.003) discard_fragment();
            float midContrast = smoothstep(5.0, 10.5, u.scale) * (1.0 - smoothstep(13.5, 21.0, u.scale));
            float toneSpreadBoost = midContrast*(0.34 + 0.10*u.seasonWeights.x);
            float seasonalChromaLift = midContrast*dot(u.seasonWeights,float4(0.24,0.16,0.14,0.20));
            float tone = saturate(soil*0.36 + 0.31 + middle*(across*0.48 + (lo-hi)*0.19)
                                  + toneSpreadBoost*(across + (lo-hi)*0.45) + tuft*0.17);
            float3 clay = float3(0.49,0.371,0.238);
            float3 crop = float3(0.70,0.602,0.384);
            crop = mix(crop,float3(0.60,0.606,0.351),u.seasonWeights.y);
            crop = mix(crop,float3(0.509,0.553,0.319),u.seasonWeights.z);
            crop = mix(crop,float3(0.766,0.622,0.352),u.seasonWeights.w);
            crop = mix(crop,float3(0.764,0.669,0.48),u.seasonWeights.x);
            float3 grass = mix(float3(0.494,0.505,0.282),float3(0.724,0.63,0.418),u.seasonWeights.x);
            float3 spread = (crop-clay)*seasonalChromaLift;
            clay -= spread*0.45;
            crop += spread*0.55;
            grass += (crop-grass)*seasonalChromaLift;
            float3 land = mix(clay,crop,tone);
            land += midContrast*((grass-clay)*(0.12*(hi-lo)-0.19*across) + (crop-grass)*0.18*(1.0-lo-hi));
            if (middle > 0.0) {
                float strip = middle*saturate((0.017+feather-edge)/(2.0*feather))*min(1.0,0.017/feather);
                float grain = nearInk*(1.0-smoothstep(0.23,0.50,8.0*max(pixel.y,pixel.x)));
                grain *= smoothstep(0.04,0.19,min(edge,fray))*(0.4+0.6*tone);
                if (grain > 0.001) {
                    float rows = y*(6.4+1.7*soil+1.1*lo-1.4*hi) + x*(0.82*bend+1.73*across+0.87*hi-0.69*lo);
                    land *= 1.0 + grain*0.056*cos(6.2831853*rows + tuft);
                }
                land = mix(land,mix(clay,grass,0.48+tuft*0.48),seam*0.42);
                land = mix(land,clay*(0.87-0.14*midContrast),strip);
            }
            land = mix(mix(clay,grass,0.62+0.40*tuft),land,smoothstep(-0.09,0.13,fray));
            land = mix(land,mix(grass,clay,0.62),silt);
            land = mix(land,float3(0.298,0.351,0.279),ditch);
            float4 weather = localWeather(in.place.xy,u,field);
            land = mix(land,float3(0.90,0.90,0.85),weather.r*0.55);
            land *= u.landTint.rgb*(1.0-weatherShadow(in.place.xy,weather,u));
            float ink = farInk*(0.19 + middle*0.32 + midContrast*0.19 + nearInk*0.23)*mix(0.78,1.0,u.pad2);
            return float4(inMoonlight(land,u.landTint.w,0.0),ink*coverage);
        }
        if (in.finish.z < -0.5) {
            float alt = in.finish.x, close = in.finish.y;
            if (alt <= 41.0 || close <= 0.0005) discard_fragment();
            // Continuous normals carry the main ridge. Broken bedding follows
            // its elevation, and snow holds on shelves rather than cliff walls.
            float3 rawFace = cross(dfdx(in.place),dfdy(in.place));
            float3 face = rawFace*sign(rawFace.z)*rsqrt(max(1e-18,dot(rawFace,rawFace)));
            // The shared normals carry broad hillsides. Expose a small
            // amount of face detail only on steep, rocky ground, so a low
            // slope cannot reveal the edges of its rendering triangles.
            float crag = smoothstep(0.19,0.57,length(in.color.xy));
            float3 normal = normalize(mix(in.color.xyz,face,crag*0.16) + float3(0.0,0.0,0.0001));
            float grade = in.color.w;
            float2 xy = in.place.xy;
            float slope = saturate(length(normal.xy)*1.72 + grade*0.31);
            // Reveal relief with the same continuous grades as the mesh.
            // Its height and the supports for trees never change here.
            float rise = smoothstep(0.04,0.49,slope)*smoothstep(0.05,0.90,u.fxParams.x);
            float cover = smoothstep(41.0,57.0,alt) * (close + 0.68*close*(1.0-close)*rise);
            if (cover < 0.003) discard_fragment();
            float ridge = fbm2(xy*0.58 + normal.xy*0.78);
            float debris = surfaceGrain(xy*2.22 + ridge*1.78, u.lightGrain);
            float zBand = alt*0.17 + ridge*1.6 + debris*0.42;
            float gouge = 1.0-smoothstep(0.035,0.18,abs(fract(zBand)-0.5));
            float4 weather = localWeather(in.place.xy, u, field);
            float shelter = weatherShadow(in.place.xy, weather, u);
            float facet = (ridge-0.5)*0.26 + (debris-0.5)*0.13;
            // Reinforce broad shoulders using only shared vertex normals.
            // The narrow per-triangle rock highlights stay independently capped.
            float facing = dot(in.color.xy,float2(-0.7071,-0.7071));
            float aspect = facing*rsqrt(0.029+facing*facing);
            float light = dot(normal,float3(-0.65,-0.63,0.426)) + facet;
            float litFace = saturate(light + aspect*rise*0.19);
            float3 woodland = mix(float3(0.22,0.315,0.226),float3(0.52,0.55,0.338),ridge);
            float3 slate = mix(float3(0.245,0.287,0.316),float3(0.63,0.539,0.404),ridge);
            float3 rock = mix(woodland,slate,saturate(smoothstep(52.0,73.0,alt)*0.90+slope*0.54));
            rock *= 0.94+(debris-0.47)*0.35-gouge*slope*0.23;
            float residue = meltingSnow(xy,smoothstep(32.0,85.0,alt),1.0-saturate(light),u,drifts);
            float drift = max(weather.r,residue*(1.0-max(weather.b,weather.g)))*u.fxParams2.y;
            float snowline = alt + 9.0*ridge + 4.0*debris - slope*8.0 + 19.0*drift;
            float snow = smoothstep(74.0,88.0,snowline) * smoothstep(0.46,0.91,normal.z);
            float wind = saturate((ridge-0.5)*1.5 + debris*0.4 + slope*0.9);
            snow *= 1.0 - 0.81*smoothstep(0.60,0.96,wind);
            if (u.fxParams2.z > 0.5 && u.scale > 8.0) {
                // At tabletop distance a steep face should already read as
                // rock. The original height ramp still carries its geometry.
                float nearRock = smoothstep(8.0, 15.0, u.scale);
                float exposure = nearRock*rise*0.54;
                cover = mix(cover,smoothstep(41.0,57.0,alt),exposure);
                float scree = smoothstep(0.55, 0.83, debris) * smoothstep(0.19, 0.59, slope);
                float shelterLine = smoothstep(0.25, 0.82, normal.z) * (1.0 - wind);
                float driftEdge = smoothstep(0.06, 0.43, snow) * (1.0 - snow);
                snow += nearRock * driftEdge * shelterLine * (0.35 + 0.38 * gouge);
                rock *= 1.0 + nearRock * (scree * 0.16 - gouge * slope * 0.13);
                if (u.lightGrain < 0.5) {
                    // Broad beds follow the elevation, with only a little
                    // erosion along their edge. Pair a sunlit broken rim
                    // with a wider undercut, then lose both in the scree.
                    float bed = alt*0.235 + (ridge-0.5)*0.30;
                    float px = fwidth(bed);
                    float shelf = fract(bed)-0.5;
                    float wall = smoothstep(0.16,0.59,slope);
                    float bedding = nearRock*wall*(1.0-smoothstep(0.115,0.34,px))
                                  * smoothstep(0.14,0.52,ridge*0.65+debris*0.35);
                    float lip = 1.0-smoothstep(0.022,0.105+px,abs(shelf-0.096));
                    float recess = 1.0-smoothstep(0.038,0.205+px,abs(shelf+0.079));
                    rock *= 1.0+bedding*((0.17+litFace*0.19)*lip-0.32*recess);
                    float foot = nearRock*(1.0-wall)*smoothstep(0.08,0.28,slope)
                               * (1.0-smoothstep(52.0,68.0,alt));
                    rock *= 1.0 + bedding*rockFracture(ridge,debris,litFace,max(px,1.0/u.scale));
                    rock = mix(rock,mix(woodland,slate,0.77)*1.14,foot*(0.34+0.51*scree));
                }
            }
            rock = mix(rock,float3(0.931,0.965,1.0),snow);
            float3 shade = mix(float3(0.32,0.43,0.595),float3(1.25,1.19,1.092),litFace);
            rock *= mix(float3(1.0),shade,u.lighting)*(1.0-shelter);
            rock *= u.landTint.rgb;
            return float4(inMoonlight(rock, u.landTint.w, 0.0),cover*mix(0.43,0.94,u.pad2));
        }
        if (in.finish.y == -8.0) {
            float falloff = saturate(1.0 - dot(in.color.xy, in.color.xy));
            float alpha = in.color.w * falloff * falloff * 0.29;
            if (alpha < 0.002) discard_fragment();
            return float4(0.115, 0.090, 0.066, alpha);
        }
        if (in.finish.y == -7.0) {
            float pigment = smoothstep(0.0,0.14,in.color.w) * smoothstep(9.0,19.0,u.scale);
            if (pigment < 0.012) discard_fragment();
            return float4(inMoonlight(in.color.rgb,u.landTint.w,0.0),pigment*mix(0.24,0.55,u.pad2));
        }
        float4 weather = localWeather(in.place.xy, u, field);
        float shelter = weatherShadow(in.place.xy, weather, u);
        half lit = half(saturate(in.finish.y * in.finish.z));
        half night = half(saturate(in.finish.z));
        float3 rawNormal = cross(dfdx(in.place), dfdy(in.place));
        float3 gNormal = rawNormal * rsqrt(max(1e-18, dot(rawNormal, rawNormal)));
        // Derive camera-facing ray from orthographic tabletop cameraBasis so gNormal is
        // guaranteed outward-facing on every wall, roof, spire and dome regardless of winding.
        float4 cb = u.cameraBasis;
        float3 viewDir = normalize(float3(cb.y * cb.w, cb.x * cb.w, max(0.05, cb.z)));
        if (dot(gNormal, viewDir) < 0.0) gNormal = -gNormal;
        if (in.finish.y == -9.0) {
            return fieldCloth(in.color,in.finish.x,gNormal,0.0,in.finish.z,
                              u.lighting,float(shelter),weather,u.fxParams2.y);
        }
        float up = abs(gNormal.z);

        half3 rgb = half3(in.color.rgb);
        if (u.lighting > 0.01) {
            half lightAmt = half(u.lighting);
            float3 sunDir = normalize(float3(-0.62, -0.58, 0.53));
            half ndl = half(saturate(dot(gNormal, sunDir) * 0.5 + 0.5));
            half3 sunTint = mix(half3(0.86h, 0.90h, 0.97h), half3(1.13h, 1.07h, 0.97h), ndl);
            half shadeBlend = 0.40h * lightAmt * (1.0h - night * 0.68h) * (1.0h - lit);
            rgb *= mix(half3(1.0h), sunTint, shadeBlend);

            // Crisp sunlight specular glint on glazed roofs, turquoise domes & carved marble.
            float3 halfVec = normalize(sunDir + viewDir);
            half spec = half(pow(max(0.0, dot(gNormal, halfVec)), 22.0));
            half roofGloss = half(smoothstep(0.14, 0.34, in.finish.x) * smoothstep(0.22, 0.86, up));
            rgb += half3(1.0h, 0.96h, 0.87h) * (spec * 0.13h * roofGloss * lightAmt * (1.0h - night * 0.82h) * (1.0h - lit));

            // Contact AO at wall feet & plinth joins so capitals sit rooted on the ground.
            half verticalWall = half(1.0 - smoothstep(0.76, 0.96, up));
            half baseAO = mix(0.77h, 1.0h, half(smoothstep(0.015, 0.22, in.finish.x)));
            rgb *= mix(1.0h, baseAO, verticalWall * (1.0h - lit * 0.85h));

            // Near-zoom procedural micro-texture: roof tile ribs, masonry courses & flagstones.
            if (u.scale > 11.0 && u.fxParams2.z > 0.5) {
                half texFade = half(smoothstep(11.0, 22.0, u.scale)) * (1.0h - lit * 0.90h) * lightAmt;
                half grain = 0.0h;
                if (u.lightGrain < 0.5) grain = half(fbm2(in.place.xy * 6.4 + float2(in.finish.x * 5.0, -in.finish.x * 3.0)) - 0.5);
                half roofRib = half(sin(in.place.x * 34.0) * sin(in.place.y * 34.0)) * roofGloss;
                half masonry = half(sin(in.finish.x * 68.0)) * verticalWall * half(smoothstep(0.04, 0.18, in.finish.x));
                half micro = grain * 0.085h + roofRib * 0.028h + masonry * 0.024h;
                rgb *= 1.0h + micro * texFade;
            }
        }
        rgb *= (1.0h - half(shelter) * (1.0h - lit));
        if (u.weatherState.x > 0.5 && u.fxParams2.y > 0.001) {
            // The normals of projected triangles separate roofs from vertical
            // walls and columns. Lanes and wharves near grade stay uncovered.
            half roof = half(smoothstep(0.13, 0.32, in.finish.x) * smoothstep(0.46, 0.89, up)) * (1.0h - lit);
            half rain = half(weather.b * u.fxParams2.y) * roof;
            if (rain > 0.0h) {
                half runoff = half(0.5 + 0.5 * sin(in.place.x * 11.0 + in.place.y * 5.0 - u.weatherState.z * 2.2));
                rgb *= 1.0h - rain * 0.13h;
                rgb += half3(0.035h, 0.045h, 0.054h) * runoff * rain * (1.0h - 0.65h * night);
            }
            half3 frost = mix(half3(0.91h, 0.95h, 0.97h), half3(0.28h, 0.36h, 0.47h), night);
            rgb = mix(rgb, frost, min(0.79h, half(weather.r * u.fxParams2.y) * roof * 0.70h));
        }
        return float4(float3(clamp(rgb, 0.0h, 1.0h)), in.color.a);
    }
    struct StudyPalaceOut {
        float4 position [[position]];
        float4 color;
        float3 place;
        float3 finish;
        float3 smoothNormal;
        float gloss;
    };
    vertex StudyPalaceOut studyVertex(uint id [[vertex_id]],
                                      const device PalaceIn* v [[buffer(0)]],
                                      const device char4* normGloss [[buffer(1)]],
                                      constant Uniforms& u [[buffer(2)]],
                                      constant PalacePlacement* placements [[buffer(3)]],
                                      uint instance [[instance_id]]) {
        float4 scene = placements[instance].scene;
        float4 turn = placements[instance].basis;
        float4 offset = placements[instance].offset;
        StudyPalaceOut o;
        float4 a = v[id].site;
        char4 ng = normGloss[id];
        float3 nrm = float3(ng.xyz) / 127.0;
        o.gloss = saturate(float(ng.w) / 127.0);
        if (offset.w < -0.5) {
            float presence = smoothstep(11.0, 17.0, u.scale);
            float px = scene.w * u.iconZoom;
            float factor = px * offset.z / max(u.scale, 0.001);
            float3 loc = a.xyz * factor;
            loc.xy = float2(loc.x*turn.x - loc.y*turn.y, loc.x*turn.y + loc.y*turn.x);
            bool mooring = offset.w < -1.5;
            float2 anchor = scene.xy + (mooring ? offset.xy * smoothstep(13.0, 23.0, u.scale) : float2(0.0));
            float2 shift = mooring ? float2(0.0) : offset.xy*px;
            o.position = clip(anchor + loc.xy, u, shift + float2(0.0,-loc.z*u.cameraBasis.w*u.scale));
            o.position.z = 0.67 + min(0.29,loc.z*0.051);
            float4 pigment = v[id].paint;
            float3 livery = saturate(float3(turn.z,turn.w,scene.z)*0.86+0.135);
            float3 day = mix(pigment.xyz, livery*(0.57 + pigment.y*0.55), saturate(-pigment.w));
            float night = saturate(u.landTint.w);
            float3 lamps = a.w*night*float3(0.96,0.55,0.15);
            o.color = float4(day * mix(float3(1.0),float3(0.53,0.62,0.77),night) + lamps, presence);
            o.place = float3(anchor + loc.xy, loc.z);
            o.finish = float3(a.z,offset.w == -0.75 ? -9.0 : a.w,night);
            float3 wn = float3(nrm.x*turn.x - nrm.y*turn.y, nrm.x*turn.y + nrm.y*turn.x, nrm.z);
            o.smoothNormal = normalize(wn + float3(0.0, 0.0, 1e-5));
            return o;
        }
        float4 b = u.cameraBasis;
        float3 point = a.xyz * scene.w;
        point.x *= turn.z;
        point.y *= offset.z;
        point.xy = float2(point.x * turn.x - point.y * turn.y, point.x * turn.y + point.y * turn.x);
        point.z *= turn.w;
        if (offset.w >= 1.0) {
            point.z += dot(offset.xy, point.xy);
        } else {
            point.xy += offset.xy;
        }
        o.position = clip(scene.xy + point.xy, u, float2(0.0, -point.z * b.w * u.scale));
        o.position.z = 0.45 + point.z * 0.055;
        float dusk = saturate(u.landTint.w);
        float district = fract(dot(scene.xy, float2(0.037,0.079)));
        float shift = clamp(0.11 + district * 0.12 + 0.06 * abs(a.x) + 0.05 * (3.6 - a.y), 0.08, 0.79);
        float lights = smoothstep(shift, shift + 0.17, dusk);
        float3 day = v[id].paint.xyz;
        float3 evening = day * float3(0.32,0.46,0.66) + float3(0.012,0.022,0.039);
        float3 glow = lights * a.w * float3(1.02,0.61,0.22);
        float3 bounce = float3(0.14,0.065,0.02) * lights * v[id].paint.w * max(0.0, 1.0 - abs(a.x)*0.5);
        o.color = float4(mix(day, evening, dusk) + glow + bounce, 1.0);
        o.place = float3(scene.xy + point.xy, point.z);
        o.finish = float3(a.z,a.w,dusk);
        float3 wn = float3(nrm.x * (turn.z < 0.0 ? -1.0 : 1.0), nrm.y / max(0.05, abs(offset.z)), nrm.z / max(0.05, turn.w));
        wn.xy = float2(wn.x * turn.x - wn.y * turn.y, wn.x * turn.y + wn.y * turn.x);
        o.smoothNormal = normalize(wn + float3(0.0, 0.0, 1e-5));
        return o;
    }
    fragment float4 studyFragment(StudyPalaceOut in [[stage_in]], constant Uniforms& u [[buffer(2)]],
                                  texture2d<float> field [[texture(7)]]) {
        float4 weather = (u.weatherState.x > 0.5) ? localWeather(in.place.xy, u, field) : float4(0.0);
        half shelter = half(weatherShadow(in.place.xy, weather, u));
        half lit = half(saturate(in.finish.y * in.finish.z));
        half night = half(saturate(in.finish.z));
        float4 cb = u.cameraBasis;
        float3 viewDir = normalize(float3(cb.y * cb.w, cb.x * cb.w, max(0.05, cb.z)));
        float nLen = length(in.smoothNormal);
        float3 gNormal;
        if (nLen > 0.01) {
            gNormal = in.smoothNormal / nLen;
            // Thin double-sided trim (pennants, lanterns) lights cleanly from either side.
            if (dot(gNormal, viewDir) < -0.25) gNormal = -gNormal;
        } else {
            float3 rawNormal = cross(dfdx(in.place), dfdy(in.place));
            gNormal = rawNormal * rsqrt(max(1e-18, dot(rawNormal, rawNormal)));
            if (dot(gNormal, viewDir) < 0.0) gNormal = -gNormal;
        }
        if (in.finish.y == -9.0) {
            return fieldCloth(in.color,in.finish.x,gNormal,in.gloss,in.finish.z,
                              u.lighting,float(shelter),weather,u.fxParams2.y);
        }
        float up = abs(gNormal.z);
        half gloss = half(in.gloss);

        half3 rgb = half3(in.color.rgb);
        if (u.lighting > 0.01) {
            half lightAmt = half(u.lighting);
            float3 sunDir = normalize(float3(-0.62, -0.58, 0.53));
            half ndl = half(saturate(dot(gNormal, sunDir) * 0.5 + 0.5));
            half3 sunTint = mix(half3(0.84h, 0.89h, 0.97h), half3(1.15h, 1.08h, 0.96h), ndl);
            half shadeBlend = 0.44h * lightAmt * (1.0h - night * 0.68h) * (1.0h - lit);
            rgb *= mix(half3(1.0h), sunTint, shadeBlend);

            // Material-driven Blinn-Phong specular highlight on smooth domes, glazed tiles & armour.
            float3 halfVec = normalize(sunDir + viewDir);
            float specExp = mix(14.0, 38.0, float(gloss));
            half spec = half(pow(max(0.0, dot(gNormal, halfVec)), specExp));
            half glossWeight = mix(0.035h, 0.24h, gloss) * (0.42h + 0.58h * half(smoothstep(0.08, 0.86, up)));
            rgb += half3(1.0h, 0.96h, 0.87h) * (spec * glossWeight * lightAmt * (1.0h - night * 0.78h) * (1.0h - lit));

            // Crisp Fresnel rim light separates curved towers, domes & figurines from terrain.
            half rim = half(pow(1.0 - saturate(dot(gNormal, viewDir)), 3.2));
            half3 rimTint = mix(half3(0.95h, 0.90h, 0.78h), half3(0.42h, 0.58h, 0.84h), night);
            rgb += rimTint * (rim * (0.042h + 0.072h * gloss) * lightAmt * (1.0h - lit));

            // Contact AO at plinth/base joins keeps landmarks grounded on terraces.
            half verticalWall = half(1.0 - smoothstep(0.76, 0.96, up));
            half baseAO = mix(0.76h, 1.0h, half(smoothstep(0.015, 0.22, in.finish.x)));
            rgb *= mix(1.0h, baseAO, verticalWall * (1.0h - lit * 0.85h));

            // Near-zoom stone & tile micro-grain, attenuated on sleek glossy gold/turquoise domes.
            if (u.scale > 11.0 && u.fxParams2.z > 0.5) {
                half texFade = half(smoothstep(11.0, 22.0, u.scale)) * (1.0h - lit * 0.90h) * (1.0h - gloss * 0.62h) * lightAmt;
                half grain = 0.0h;
                if (u.lightGrain < 0.5) grain = half(fbm2(in.place.xy * 6.4 + float2(in.finish.x * 5.0, -in.finish.x * 3.0)) - 0.5);
                half masonry = half(sin(in.finish.x * 68.0)) * verticalWall * half(smoothstep(0.04, 0.18, in.finish.x));
                rgb *= 1.0h + (grain * 0.078h + masonry * 0.022h) * texFade;
            }
        }
        rgb *= (1.0h - shelter * (1.0h - lit));
        if (u.weatherState.x > 0.5 && u.fxParams2.y > 0.001) {
            half roof = half(smoothstep(0.13, 0.32, in.finish.x) * smoothstep(0.46, 0.89, up)) * (1.0h - lit);
            half rain = half(weather.b * u.fxParams2.y) * roof;
            if (rain > 0.0h) {
                half runoff = half(0.5 + 0.5 * sin(in.place.x * 11.0 + in.place.y * 5.0 - u.weatherState.z * 2.2));
                rgb *= 1.0h - rain * 0.13h;
                rgb += half3(0.038h, 0.048h, 0.058h) * runoff * rain * (1.0h - 0.65h * night);
            }
            half3 frost = mix(half3(0.91h, 0.95h, 0.97h), half3(0.28h, 0.36h, 0.47h), night);
            rgb = mix(rgb, frost, min(0.79h, half(weather.r * u.fxParams2.y) * roof * 0.70h));
        }
        return float4(float3(clamp(rgb, 0.0h, 1.0h)), in.color.a);
    }
    static float hashFromSeed(float2 p) { p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float2 hashSeed(float2 cell) { return fract(cell * float2(123.34, 456.21)); }
    static float hash21(float2 p) { return hashFromSeed(hashSeed(p)); }
    // A short-lived annulus at fixed ground coordinates. Only water
    // fragments call this function; roofs and land never receive rings.
    static float rainContact(float2 world, float weight, constant Uniforms& u) {
        if (u.weatherState.w < 0.5 || weight < 0.01 || u.scale <= 2.0) return 0.0;
        float2 p = world * 0.44;
        float h = hash21(floor(p) + 8.31);
        float phase = fract(u.weatherState.z * (1.16 + h * 0.68) + 7.0 * h);
        float2 offset = (fract(float2(17.7, 53.2) * h) - 0.5) * 0.36;
        float d = length(fract(p) - 0.5 - offset);
        float width = clamp(0.40 / u.scale, 0.015, 0.055);
        float ring = 1.0 - smoothstep(width * 0.18, width, abs(d - phase * 0.26));
        float fade = smoothstep(0.02, 0.14, phase) * (1.0 - smoothstep(0.31, 0.98, phase));
        return ring * fade * weight * smoothstep(2.0, 9.0, u.scale) * u.fxParams2.y;
    }
    static float vnoise(float2 p) {
        float2 i = floor(p), f = fract(p), w = f * f * (3.0 - 2.0 * f);
        // Opposite edges share one coordinate. Keep the high corner in
        // world coordinates until after the multiply, including negative cells.
        float2 lo = hashSeed(i), hi = hashSeed(i + float2(1.0));
        float a = hashFromSeed(lo), b = hashFromSeed(float2(hi.x, lo.y));
        float c = hashFromSeed(float2(lo.x, hi.y)), d = hashFromSeed(hi);
        return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
    }
    static float fbm2(float2 p) {
        return vnoise(p) * 0.65 + vnoise(p * 2.04 + float2(17.1, 9.2)) * 0.35;
    }
    static float fbm(float2 p) {
        float v = 0.0, a = 0.54;
        for (int k = 0; k < 3; k++) { v += a * vnoise(p); p = p * 2.03 + float2(17.1, 9.2); a *= 0.48; }
        return v;
    }
    // 统一西北御案主光（纯解析零噪声：西北角温润暖阳，东南角柔和古意）
    static float3 studioLight(float2 uv, float strength) {
        float diag = clamp(1.0 - (uv.x * 0.55 + uv.y * 0.45), 0.0, 1.0);
        float3 nwSun = float3(1.032, 1.018, 0.988);
        float3 seDepth = float3(0.946, 0.942, 0.954);
        return mix(float3(1.0), mix(seDepth, nwSun, diag), strength);
    }

    // 政区与山水共用顶点和相机。在顶点阶段混合，不再栅格化一遍地图。
    static float4 landscapeColor(float4 political, const device uchar4* terrain, uint id, float weight) {
        if (weight <= 0.0) return political;
        float3 natural = float3(terrain[id].rgb) / 255.0;
        float light = dot(natural, float3(0.299, 0.587, 0.114));
        float3 wash = mix(float3(0.09, 0.27, 0.25), float3(0.88, 0.87, 0.69), smoothstep(0.12, 0.96, light));
        float3 jade = mix(natural * float3(0.87, 1.02, 1.04), wash, 0.40);
        // 保留少量国色以便辨认归属、高亮与外交关系。
        return float4(mix(political.rgb, jade, 0.84 * weight), political.a);
    }
    vertex LandOut cellVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]],
                              const device float4* colors [[buffer(1)]], constant Uniforms& u [[buffer(2)]],
                              const device uchar4* terrain [[buffer(5)]]) {
        LandOut o; float2 w = positions[id];
        o.position = clip(w, u, float2(0.0)); o.color = landscapeColor(colors[id], terrain, id, u.pad3); o.world = w; o.scale = u.scale; return o;
    }
    struct ApproachVertex { packed_float3 position; packed_float4 color; };
    vertex ColorOut approachVertex(uint id [[vertex_id]], const device ApproachVertex* v [[buffer(0)]],
                                   constant Uniforms& u [[buffer(2)]]) {
        ColorOut o;
        float3 p = float3(v[id].position);
        o.position = clip(p.xy, u, float2(0.0, -p.z * u.cameraBasis.w * u.scale));
        o.color = float4(v[id].color);
        o.color.rgb = inMoonlight(o.color.rgb, u.landTint.w, 0.0);
        o.color.a *= u.alpha;
        return o;
    }
    struct ColoredVertex { packed_float2 position; packed_float4 color; };
    vertex ColorOut coloredVertex(uint id [[vertex_id]], const device ColoredVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        ColorOut o;
        float2 pos = float2(v[id].position);
        // Only the dedicated route draws bind six vertices per segment. Recover
        // its centreline and retract the square caps as well as the stroke.
        if (u.pad3 < 0.0) {
            uint slot = id%6u, base = id-slot;
            bool start = slot == 0u || slot == 1u || slot == 4u;
            float2 p = float2(v[base + (start ? 0u : 2u)].position);
            float2 q = float2(v[base + (start ? 1u : 5u)].position);
            float2 n = (p-q)*0.5;
            float2 axis = float2(n.y,-n.x);
            float2 path = (p+q)*0.5 + (start ? axis : -axis);
            float k = min(1.0,-u.pad3/max(0.001,length(p-q)*u.scale));
            pos = mix(path,pos,k);
        }
        o.position = clip(pos,u,float2(0.0));
        o.color = float4(v[id].color);
        o.color.a *= u.alpha;
        return o;
    }
    fragment float4 colorFragment(ColorOut in [[stage_in]]) { return in.color; }

    // v16.0.0 博物馆级解析水文河流着色器：下凹暖褐河岸柔影 + fwidth 丝滑抗锯齿 + 随海面色板联动的深心浅岸渐变 + 顺流微光波纹
    struct RiverVertex { packed_float2 position; packed_float2 uv; };
    struct RiverParams { float4 deepColor; float4 shallowColor; float4 bankColor; };
    struct RiverOut {
        float4 position [[position]]; float2 uv; float2 world; float scale; float alpha; float2 turns;
        float4 firstBend, secondBend; float2 arms;
    };
    vertex RiverOut riverVertex(uint id [[vertex_id]], const device RiverVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        RiverVertex rv = v[id];
        RiverOut o;
        o.position = clip(float2(rv.position), u, float2(0.0));
        o.uv = float2(rv.uv);
        // River strips stay in [-1,1]. A shore triangle may have two
        // surveyed ends, always at slots 0 and 1. Keep their weights
        // separate so two nearby capes do not bow the whole segment.
        o.turns = float2(0.0);
        o.firstBend = o.secondBend = float4(0.0);
        o.arms = float2(0.0);
        if (abs(o.uv.x) > 1.5) {
            // LakeShelf.encodeTurn stores two independent axes even if the
            // endpoints of this triangle have different kinds of coast.
            uint bits = as_type<uint>(abs(o.uv.x)) & 0x7fffffu;
            float weight = 0.5 + float(bits >> 18u) / 62.0;
            float tip = sign(o.uv.x) * weight;
            bool first = id%3u == 0u;
            o.turns = first ? float2(tip,0.0) : float2(0.0,tip);
            if ((bits & 15u) != 0u && u.scale > 8.0) {
                float2 axis = float2(float((bits >> 11u) & 127u),float((bits >> 4u) & 127u)) / 63.0 - 1.0;
                float4 bend = float4(float2(rv.position), axis) * weight;
                float arm = float(bits & 15u) * 0.25 * weight;
                if (first) { o.firstBend = bend; o.arms.x = arm; }
                else { o.secondBend = bend; o.arms.y = arm; }
            }
            o.uv.x = 0.0;
        }
        o.world = float2(rv.position);
        o.scale = u.scale;
        o.alpha = u.alpha;
        return o;
    }
    // Exposed damp soil loses its thin coat first. Only use snow that is
    // falling here or remains in the same dated deposit as the ground.
    static float bankDusting(float dry, float grain, float fresh, float deposited, float cleared, float gain) {
        float retained = max(0.0,deposited-(1.0-dry)*0.58*(1.0-deposited));
        float snow = max(fresh,retained)*(1.0-cleared);
        float crust = smoothstep(0.27,0.76,grain+snow*0.17);
        return min(0.74,snow*dry*(0.46+0.25*crust)*gain);
    }
    static float3 snowOnBank(float3 rgb, float2 world, float dry, float grain, float4 weather,
                             constant Uniforms& u, texture2d<float> reliefAtlas, texture2d<float> drifts) {
        if (dry <= 0.0 || u.weatherState.w < 0.5 ||
            (weather.r <= 0.005 && u.snowState.x < 0.0)) return rgb;
        float height = 0.0, shade = 0.0;
        if (u.snowState.x >= 0.0 && u.weatherState.y > 0.5) {
            constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
            float4 relief = reliefAtlas.sample(s,world/float2(u.mapWidth,u.mapHeight),level(0.0));
            height = relief.a;
            shade = 1.0-smoothstep(0.72,0.99,relief.g);
        }
        float old = meltingSnow(world,height,shade,u,drifts);
        float gain = mix(0.55,1.0,u.pad2)*u.fxParams2.y;
        float dust = bankDusting(dry,grain,weather.r,old,max(weather.g,weather.b),gain);
        return mix(rgb,float3(0.95,0.97,0.99)-shade*0.09,dust);
    }
    // Two tangent lines meet in the bisector frame at axial*s = |lateral|*c.
    // Replace the absolute value inside the bend with a parabola that has
    // the same value and derivative at either end. Both triangles see the
    // same distance regardless of the direction of their internal diagonal.
    static float strandDistance(float axial, float lateral, float c, float s, float arm) {
        float radius = arm * s;
        float gap = max(0.0, radius - abs(lateral));
        return axial * s - c * (abs(lateral) + 0.5 * gap * gap / radius);
    }
    static float3 strandBend(RiverOut in, float detail) {
        if (detail <= 0.0 || max(in.arms.x,in.arms.y) <= 0.0) return float3(0.0);
        bool first = abs(in.turns.x) >= abs(in.turns.y);
        float turn = first ? in.turns.x : in.turns.y;
        float weightedArm = first ? in.arms.x : in.arms.y;
        if (abs(turn) < 0.04 || weightedArm <= 0.0) return float3(0.0);
        float inverse = 1.0 / abs(turn);
        float4 bend = (first ? in.firstBend : in.secondBend) * inverse;
        float arm = weightedArm * inverse;
        float2 delta = in.world - bend.xy;
        float radius2 = arm * arm;
        float flow = detail * (1.0-smoothstep(0.81*radius2,1.5625*radius2,dot(delta,delta)))
                   * (1.0-smoothstep(0.65,0.96,in.uv.x));
        float c = clamp(length(bend.zw),0.10,0.98);
        float s = sqrt(1.0-c*c);
        float2 axis = bend.zw/c;
        float lateral = dot(delta,float2(-axis.y,axis.x));
        float gap = strandDistance(dot(delta,axis),lateral,c,s,arm);
        float curl = sign(turn)*(1.0-smoothstep(0.0,arm*s,abs(lateral)));
        return float3(-sign(turn)*gap,flow,curl);
    }
    // Water and its ink share one zoom ramp. Leave the fallback line alone
    // until both faces of the surveyed lake shelf are actually available.
    static float lakeStrandCoverage(float scale) {
        return smoothstep(3.8, 8.4, scale);
    }
    fragment float4 lakeShelfFragment(RiverOut in [[stage_in]], constant Uniforms& u [[buffer(2)]],
                                      texture2d<float> field [[texture(7)]], texture2d<float> reliefAtlas [[texture(8)]],
                                      texture2d<float> drifts [[texture(10)]]) {
        // A stable sand tongue on a shallow bank, shingle under steeper
        // slopes. Neighbouring triangles sample the same world-space grains.
        float wet = step(0.0,in.uv.y);
        bool tidal = abs(in.uv.y) > 2.5;
        float steep = saturate(abs(in.uv.y)-(tidal ? 3.0 : 1.0));
        float bay = vnoise(in.world*float2(0.79,0.93));
        // Keep the shingle off the map axes, especially at long north-south inlets.
        float2 shingleUV = float2(0.8*in.world.x+0.6*in.world.y,0.8*in.world.y-0.6*in.world.x);
        float grain = vnoise(shingleUV*float2(3.7,4.9)+bay*1.5);
        float shelf = smoothstep(0.14,0.86,bay*0.76+grain*0.24);
        float span = 0.35 + 0.63*shelf;
        float bankDetail = smoothstep(8.0,18.0,in.scale);
        // Adjacent cells agree at the surveyed edge. Ease each endpoint to
        // zero before the midpoint so two nearby bends never fill a strait.
        float2 ends = abs(in.turns);
        float2 profile = smoothstep(float2(0.50),float2(0.89),ends);
        if (bankDetail > 0.0) {
            // Both endpoint weights lose the inward barycentric fraction.
            // Recover their along-shore distance near the join, then let
            // the curve fall off before the far edge of this narrow fan.
            // The midpoint, harbour and river masks stay exactly zero.
            float fade = max(0.0,in.uv.x-0.38);
            float width = 1.0-in.uv.x+1.2*fade*fade;
            float2 arc = saturate(ends*(2.0/width)-1.0);
            float2 bevel = arc*arc*(1.46-0.46*arc);
            profile = mix(profile,bevel,bankDetail);
        }
        profile *= sign(in.turns);
        float curl = profile.x + profile.y;
        // Retire the diagonal-based offset on these two arms, including
        // outside the fillet. Leaving it there creates a second, sharp lip.
        float contourDetail = smoothstep(8.0,14.0,in.scale);
        curl -= contourDetail * dot(profile,step(float2(0.0001),in.arms));
        float3 bend = strandBend(in,contourDetail);
        curl = mix(curl,bend.z,bend.y);
        float reach = abs(curl);
        float t = in.uv.x/mix(span,1.0,reach*0.94);
        float wash = 1.0-smoothstep(0.24+0.22*reach*bankDetail,1.0,t);
        float focus = tidal ? smoothstep(3.8,13.0,in.scale) : lakeStrandCoverage(in.scale);
        // Both polygons must be fully covered at the shared centreline.
        // Exposing even a little of the contrasting political fill here
        // produces a straight hairline through the curved wet material.
        float seam = 1.0-smoothstep(0.045,0.32,t);
        float sand = smoothstep(0.23,0.80,shelf+grain*0.24-steep*0.46);
        float across = (2.0*wet-1.0)*t + (tidal ? 0.72 : 0.52)*curl;
        float channel = ((bay-0.5)*(0.31+0.32*bankDetail) + (grain-0.5)*0.10)*(1.0-0.76*reach);
        across = mix(across,bend.x,bend.y);
        if (tidal) {
            sand = saturate(sand-0.29*curl);
            float tide = smoothstep(-0.27,0.29,across+channel);
            half hSand = half(sand);
            half hTide = half(tide);
            half3 stones = mix(half3(0.36h,0.34h,0.27h),half3(0.80h,0.69h,0.46h),hSand);
            half3 shallows = mix(half3(0.27h,0.44h,0.42h),half3(0.68h,0.77h,0.58h),hSand);
            half3 beach = mix(stones*half3(u.landTint.xyz),shallows*half3(u.seaTint.xyz),hTide);
            float damp = 1.0-smoothstep(0.025,0.28,abs(across+channel));
            float pixel = min(0.24,fwidth(across+channel));
            float lace = smoothstep(0.53,0.80,grain+bay*0.15)
                       * (1.0-smoothstep(0.02,0.10+0.55*pixel,abs(across+channel-0.24)))
                       * (1.0-0.52*smoothstep(0.09,0.24,pixel));
            beach = beach*(1.0h-0.19h*half(damp)) + half((grain-0.50)*0.18 + lace*0.16);
            if (bankDetail > 0.0 && u.lightGrain < 0.5) {
                // A sand spit projects into the shallows on low banks.
                // High headlands retain a darker, narrow submerged shelf.
                float contour = across+channel - (0.24+0.19*sand+0.22*(bay-0.5));
                float bar = 1.0-smoothstep(0.03,0.17+0.41*pixel,abs(contour));
                float toe = 1.0-smoothstep(0.025,0.145+0.41*pixel,abs(contour-0.17));
                float shingle = smoothstep(0.28,0.76,grain+0.14*bay);
                beach *= 1.0h + half(bankDetail*(bar*sand*shingle*0.32-toe*(0.12+0.14*steep)));
            }
            if (wet < 0.5 && wash > 0.0 && u.weatherState.w > 0.5) {
                float dry = smoothstep(0.045,0.40,t+(grain-0.5)*0.08)*(1.0-tide)*(1.0-0.68*damp);
                beach = half3(snowOnBank(float3(beach),in.world,dry,grain,localWeather(in.world,u,field),u,reliefAtlas,drifts));
            }
            float full = 1.0-0.48*smoothstep(0.0,0.74,t)*(1.0-max(seam,reach));
            return float4(float3(inMoonlightHalf(beach,half(u.landTint.w),hTide)),focus*wash*full);
        }
        half hSand = half(sand);
        // Meet on damp clay instead of snapping from soil to lake bed at
        // the triangle edge. Snow still belongs to the dry polygon only.
        float strand = across + 0.56*channel;
        half hWet = half(smoothstep(-0.22,0.24,strand));
        half3 clay = mix(half3(0.29h,0.27h,0.20h),half3(0.72h,0.61h,0.39h),hSand);
        half3 bed = mix(half3(0.26h,0.45h,0.40h),half3(0.67h,0.73h,0.51h),hSand);
        half3 color = mix(clay,bed,hWet);
        float fringe = 1.0-smoothstep(0.0,0.34,abs(strand));
        color = mix(color,half3(0.39h,0.40h,0.28h)+hSand*0.17h,half(fringe*0.76));
        color += half((grain-0.50)*0.21);
        // Pale, broken sand tongues end in a deeper submerged lip. The two
        // banks agree at t == 0, even at a curled inlet or a steep headland.
        if (in.scale > 4.0 && wash > 0.0) {
            float line = strand - (0.21 + 0.19*sand + 0.25*(bay-0.5));
            float width = 0.105 + 0.41/in.scale;
            float shoal = smoothstep(0.26,0.78,0.62*grain + 0.38*bay);
            float bar = (1.0-smoothstep(0.025,width,abs(line))) * shoal;
            float toe = (1.0-smoothstep(0.04,width+0.08,abs(line-0.18))) * (0.42+0.58*steep);
            half gain = half(smoothstep(4.0,11.0,in.scale));
            color *= 1.0h - half(toe*0.28)*gain;
            color += half3(0.17h,0.16h,0.11h) * half(bar) * gain;
        }
        color *= mix(half3(u.landTint.xyz),half3(u.seaTint.xyz),hWet);
        if (wet < 0.5 && wash > 0.0 && u.weatherState.w > 0.5) {
            float dry = smoothstep(0.045,0.40,t+(grain-0.5)*0.08)*(1.0-0.68*fringe);
            color = half3(snowOnBank(float3(color),in.world,dry,grain,localWeather(in.world,u,field),u,reliefAtlas,drifts));
        }
        float alpha = focus*wash*mix(0.51+0.24*fringe+0.09*shelf,1.0,max(reach,seam));
        return float4(float3(inMoonlightHalf(color,half(u.landTint.w),hWet)),alpha);
    }
    // Negative stationing is exclusive to a surveyed sea outlet. Its
    // banks disperse first and the narrow central thread reaches furthest.
    static float outletCoverage(float along, float across, float scale, float detail) {
        if (along >= 0.0 || along <= -2.0 || detail < 0.5 || scale <= 4.0) return 1.0;
        float side = smoothstep(0.0,0.88,across);
        // Only a confirmed outlet gets a negative station. Keep the core
        // wet through station -1, where the offshore current takes over.
        float threadLength = 0.26 + 0.66*side;
        float core = 0.24*(1.0-side);
        float tail = mix(core,1.0,smoothstep(0.0,threadLength,max(0.0,-1.0-along)));
        return mix(1.0,tail,smoothstep(4.0,12.0,scale));
    }
    fragment float4 riverFragment(RiverOut in [[stage_in]], constant Uniforms& u [[buffer(2)]],
                                  constant RiverParams& rp [[buffer(3)]], texture2d<float> field [[texture(7)]],
                                  texture2d<float> reliefAtlas [[texture(8)]], texture2d<float> drifts [[texture(10)]]) {
        float a = abs(in.uv.x);
        float fw = max(0.032, fwidth(a) * 1.15);
        float outerEdge = 1.0 - smoothstep(0.95 - fw, 0.96 + fw, a);
        if (outerEdge <= 0.004) discard_fragment();
        float waterMask = 1.0 - smoothstep(0.64 - fw, 0.72 + fw, a);
        float centerDepth = 1.0 - smoothstep(0.0, 0.68, a);
        half3 waterRGB = mix(half3(rp.shallowColor.rgb), half3(rp.deepColor.rgb), half(pow(centerDepth, 0.85) * 0.82));
        float detail = clamp((in.scale - 0.52) / 1.80, 0.0, 1.0);
        // Lake fills and closed shore rings have no along-stream coordinate.
        // Only shade ripples inside a river and share the sea's pause clock.
        float tm = u.fxParams2.w;
        float flow1 = sin(in.uv.y * 0.42 - tm * 1.15 + sin(in.uv.x * 3.1) * 0.45);
        float flow2 = sin(in.uv.y * 0.86 - tm * 1.75 + in.uv.x * 2.1);
        // Negative along-coordinates count up to -1 at a verified sea outlet.
        float stream = smoothstep(0.0, 0.7, abs(in.uv.y));
        float mouth = in.uv.y < 0.0 ? smoothstep(-2.6, -1.0, in.uv.y) : 0.0;
        float shimmer = (flow1 + flow2) * 0.019 * centerDepth * (0.25 + 0.75 * detail) * u.lighting * stream;
        if (u.fxParams2.z > 0.5 && in.scale > 5.0) {
            float ripple = sin(in.uv.y * 3.8 + flow2 - tm * 1.08 + in.uv.x * 1.4);
            float glint = smoothstep(0.76, 0.997, ripple) * smoothstep(-0.25, 0.64, flow1);
            shimmer += glint * stream * centerDepth * smoothstep(5.0, 18.0, in.scale) * 0.095;
        }
        waterRGB = clamp(waterRGB + half3(0.76h, 0.90h, 0.96h) * half(shimmer), 0.0h, 1.0h);
        // Keep the bed fixed under the moving current. Fade to the original
        // cross-section on small streams, historic lake rings and the outlet.
        float bankDetail = u.fxParams2.z > 0.5
            ? smoothstep(5.0,16.0,in.scale)*stream*(1.0-mouth)*(1.0-smoothstep(0.16,0.48,fw))
            : 0.0;
        float sediment = 0.0;
        if (u.fxParams2.z > 0.5 && in.scale > 4.0 &&
            (outerEdge > waterMask || (bankDetail > 0.0 && a > 0.30))) {
            sediment = vnoise(in.world * float2(1.32,1.81)) - 0.5;
        }
        float bar = 0.0, damp = 0.0;
        if (bankDetail > 0.0 && a > 0.30) {
            // The two banks see opposing phases along one continuous run.
            // All pigment stays inside the original surveyed strip.
            float amount = bankDetail*smoothstep(0.30,0.49,a);
            float bend = in.uv.x*sin(in.uv.y*0.61 + sediment*1.25);
            float sand = smoothstep(0.19,0.83,0.5+sediment*0.94+bend*0.31);
            float lip = mix(0.81,0.66,sand);
            float wetSoil = 1.0-smoothstep(0.78+0.08*sediment-fw,0.96+fw,a);
            float channel = 1.0-smoothstep(lip-0.055-fw,lip+0.067+fw,a);
            outerEdge = mix(outerEdge,wetSoil,amount);
            waterMask = mix(waterMask,min(channel,wetSoil),amount);
            bar = amount*sand*smoothstep(0.35,0.58,a)*(1.0-smoothstep(lip,lip+0.16,a));
            damp = amount*(0.42+0.48*sand)*(1.0-smoothstep(lip,0.98,a));
        }
        float bankRing = clamp(outerEdge - waterMask, 0.0, 1.0);
        float rimGlow = bankRing * smoothstep(0.55, 1.45, in.scale) * 0.11;
        rimGlow *= 1.0 + sediment * smoothstep(4.0, 16.0, in.scale);
        half3 bankTint = clamp(half3(rp.bankColor.rgb) + half3(0.18h, 0.16h, 0.12h) * half(rimGlow), 0.0h, 1.0h);
        if (bar > 0.001 || damp > 0.001) {
            half3 silt = mix(half3(rp.bankColor.rgb), half3(rp.shallowColor.rgb), 0.47h) + half3(0.18h, 0.11h, 0.025h);
            waterRGB = mix(waterRGB, silt, half(bar * 0.56));
            bankTint = mix(bankTint, silt, half(damp * 0.61));
        }
        float4 weather = localWeather(in.world, u, field);
        if (bankDetail > 0.0 && bankRing > 0.0 && a > 0.64 && u.weatherState.w > 0.5) {
            // Colour the outer soil only. The existing channel, outlet,
            // historical lake fills and the ribbon's opacity stay intact.
            float dry = bankDetail*smoothstep(0.64,0.88,a)*(1.0-waterMask)*(1.0-0.76*damp);
            bankTint = half3(snowOnBank(float3(bankTint),in.world,dry,sediment+0.5,weather,u,reliefAtlas,drifts));
        }
        half3 finalRGB = mix(bankTint, waterRGB, half(clamp(waterMask / max(0.001, outerEdge), 0.0, 1.0)));
        // Let the dark banks end before the current. Keep water over the
        // land right through the bend, then dissolve it into the shoal.
        float wash = mouth * (0.14 + 0.24 * a);
        if (mouth > 0.001) {
            finalRGB = mix(finalRGB, half3(0.52h, 0.75h, 0.71h), half(mouth * (0.68 + 0.20 * a)));
        }
        float wShad = weatherShadow(in.world, weather, u);
        if (wShad > 0.0005) finalRGB *= half(1.0 - wShad);
        if (weather.b > 0.005 && waterMask > 0.001) {
            finalRGB += half3(0.31h, 0.36h, 0.37h) * half(rainContact(in.world, weather.b * waterMask, u));
        }
        float finalAlpha = (waterMask * 0.94 * (1.0 - wash) + bankRing * 0.34 * (1.0 - mouth)) * in.alpha;
        if (mouth > 0.0) finalAlpha *= outletCoverage(in.uv.y,a,in.scale,u.fxParams2.z);
        return float4(float3(inMoonlightHalf(finalRGB, half(u.landTint.w), half(waterMask))), finalAlpha);
    }
    // Biome weights are interpolated independently. Reuse the existing two
    // grain scales for ground cover, so a close-up adds one texture fetch
    // without a second map pass, new meshes or a frame-by-frame scatter.
    static half3 groundMaterial(half3 rgb, float2 p, float4 cover, float earth,
                                float fleck, float highland, float4 weather, float winter, half power) {
        float grain = fleck - 0.5;
        float pocket = earth - 0.5 + 0.102 * sin(dot(p, float2(0.77, -0.41)) + grain * 2.0);
        if (highland > 0.08) {
            // Fine scree stays local. The height atlas supplies the ledges.
            float scree = smoothstep(0.54, 0.84, fleck + pocket * 0.35);
            half rockAmt = half(highland * (1.0 - cover.b * 0.55)) * power;
            rgb *= 1.0h + half(scree * 0.08) * rockAmt;
            rgb = mix(rgb, rgb * half3(0.95h, 0.91h, 0.86h) + half3(0.032h, 0.024h, 0.015h) * half(scree), rockAmt * 0.34h);
        }
        if (cover.r > 0.0) {
            // Long windward slopes, short lee edges and exposed coarse quartz grains.
            float wind = dot(p, float2(1.83, 3.74)) + pocket * 3.1 + grain * 0.39;
            float crest = sin(wind);
            float lee = smoothstep(0.46, 0.96, crest) * smoothstep(0.22, 0.62, earth);
            half ripple = half((crest * 0.078 - lee * 0.155 + grain * 0.092) * cover.r);
            rgb += (rgb * ripple + half3(0.044h, 0.018h, -0.038h) * half(cover.r)) * power;
        }
        if (cover.g > 0.0) {
            // Dappled sunlit crowns & cool mossy understory pockets.
            float density = smoothstep(0.14, 0.76, earth + cover.g * 0.31);
            float crown = smoothstep(0.30, 0.66, fleck + pocket * 0.28);
            float canopyTip = smoothstep(0.62, 0.90, fleck + earth * 0.22);
            half shade = half((0.68 + 0.32 * crown) * density * cover.g);
            rgb = mix(rgb, rgb * half3(0.64h, 0.86h, 0.70h) +
                half3(0.128h, 0.172h, 0.072h) * half(crown) + half3(0.045h, 0.058h, 0.018h) * half(canopyTip), shade * power);
        }
        if (cover.b > 0.0) {
            float crust = smoothstep(0.21, 0.86, earth + grain * 0.56 + winter * 0.16);
            half frost = half((0.09 + 0.42 * crust + weather.r * 0.14) * cover.b);
            rgb = mix(rgb, half3(0.858h, 0.902h, 0.922h) + half(grain * 0.095),
                      frost * half(1.0 - weather.b * 0.65) * power);
        }
        if (cover.a > 0.0) {
            float marsh = smoothstep(0.70, 0.97, cover.a);
            float grass = smoothstep(0.38, 0.78, fleck + pocket * 0.53);
            float pasture = smoothstep(0.22, 0.76, earth + 0.16 * sin(dot(p, float2(0.41, 0.57))));
            float swale = 1.0 - smoothstep(0.03, 0.17, abs(pocket + grain * 0.22));
            half hMarsh = half(marsh);
            half3 blades = mix(half3(0.052h, 0.078h, -0.016h), half3(-0.052h, 0.068h, 0.044h), hMarsh);
            half3 loam = mix(half3(-0.018h, -0.010h, -0.012h), half3(0.026h, 0.034h, -0.008h), half(pasture)) * (1.0h - hMarsh);
            rgb += (blades * half(grass) + loam - half3(0.064h, 0.040h, 0.024h) * half(swale)) * half(cover.a) * power;
        }
        return rgb;
    }

    // 地形明暗取自高程烘焙，政区只提供底色。经纬线由单独的地图开关控制。
    inline float3 reliefMultiplier(float3 shade, float strength) {
        float3 rel = clamp(shade * (255.0 / 238.0), 0.48, 1.15);
        return mix(float3(1.0), rel, clamp(strength, 0.0, 1.0));
    }

    static float2 waterShore(float alpha, float mode);

    static half3 mapMineralDye(float3 pigment, constant Uniforms& u) {
        half3 rgb = half3(pigment * u.landTint.rgb);
        half lum = dot(rgb, half3(0.299h, 0.587h, 0.114h));
        // v39.2.7 政区色矿物颜料柔化：降低刺眼饱和度，使国色如印染于棉宣舆图之上，地形图保持原貌
        if (u.pad2 < 1.0) {
            half sat = max(rgb.r, max(rgb.g, rgb.b)) - min(rgb.r, min(rgb.g, rgb.b));
            half soften = half(smoothstep(0.30, 0.82, float(sat)) * 0.10);
            half3 warmGray = half3(lum * 1.022h, lum * 0.996h, lum * 0.944h);
            rgb = mix(rgb, warmGray, soften * half(1.0 - u.pad2));
        }
        return rgb;
    }

    // Both the political ground and a temporary occupation must respond
    // to the same winter cover, rain, cloud shadows and night intensity.
    static float3 mapSeasonFinish(half3 rgb, half lum, float2 world, float scale, float2 mapUV,
                                  float4 groundRelief, float4 weather, constant Uniforms& u,
                                  texture2d<float> drifts) {
        float seasonal = u.seasonWeights.x * u.lighting;
        float k = u.lighting;
        if (k > 0.01) {
            // 解析四季地域风貌（u.pad2 == 1 为地形图全强度，政区图采用克制清透微韵，确保四季轮转绝不遮盖或浑浊列国国色）
            float sScale = mix(0.24, 1.0, u.pad2);
            float wSpring = u.seasonWeights.y;
            float wSummer = u.seasonWeights.z;
            float wAutumn = u.seasonWeights.w;
            // Printed grassland keeps the value variation of the ground.
            // In winter only vegetation shifts to dry grass and bare loam,
            // leaving political fills, water, rock and snow unaffected.
            if (u.pad2 > 0.0) {
                half green = rgb.g - max(rgb.r, rgb.b);
                half cover = smoothstep(0.035h,0.28h,green) * half(u.pad2);
                half light = dot(rgb,half3(0.299h,0.587h,0.114h));
                half3 hay = light*half3(1.14h,1.01h,0.75h) + half3(0.028h,0.014h,0.004h);
                half3 meadow = mix(rgb,light*half3(1.012h,1.018h,0.82h),0.53h);
                half cold = half(saturate(u.seasonWeights.x*1.18 + wAutumn*0.38));
                rgb = mix(rgb,mix(meadow,hay,cold),cover);
            }
            if (wSpring > 0.02) {
                float valleyMist = (1.0 - smoothstep(0.10, 0.54, groundRelief.a)) * smoothstep(0.08, 0.45, mapUV.y);
                rgb = mix(rgb, rgb * half3(0.96h, 1.07h, 0.98h) + half3(0.010h, 0.020h, 0.010h), half(wSpring * valleyMist * 0.26 * sScale * k));
            }
            if (wSummer > 0.02) {
                float sunBelt = smoothstep(0.15, 0.72, mapUV.y);
                rgb = mix(rgb, rgb * half3(1.06h, 1.03h, 0.92h) + half3(0.016h, 0.012h, -0.006h), half(wSummer * sunBelt * 0.22 * sScale * k));
            }
            if (wAutumn > 0.02) {
                float midLat = smoothstep(0.04, 0.34, mapUV.y) * (1.0 - smoothstep(0.54, 0.96, mapUV.y));
                float foliage = (sin(world.x * 0.022 + cos(world.y * 0.019) * 1.3) * 0.5 + 0.5) * 0.20 + 0.80;
                rgb = mix(rgb, rgb * half3(1.13h, 0.94h, 0.76h) + half3(0.032h, 0.012h, -0.012h), half(wAutumn * midLat * foliage * 0.36 * sScale * k));
            }
        }

        half strength = half(mix(0.46, 1.0, u.pad2) * u.fxParams2.y);
        if (weather.r > 0.005 || seasonal > 0.02 || u.snowState.x >= 0.0) {
            float height = groundRelief.a;
            float shade = 1.0 - smoothstep(0.72, 0.99, groundRelief.g);
            float deposited = meltingSnow(world,height,shade,u,drifts);
            float organic = (vnoise(world * 0.12) - 0.5) * 0.14;
            float ridge = smoothstep(0.36, 0.86, height + organic + shade * 0.08);
            float snow = max(max(weather.r,deposited) * (0.39 + 0.30 * ridge + 0.11 * shade), seasonal * ridge * 0.52);
            snow *= 1.0 - max(weather.b, weather.g);
            rgb = mix(rgb, half3(0.95h, 0.97h, 0.99h) - half(shade * 0.09), min(0.81h, half(snow) * strength));
        }
        if (weather.g > 0.005) {
            half3 parched = rgb * half3(1.10h, 0.93h, 0.72h) + half3(0.048h, 0.020h, -0.014h);
            float cN = abs(fbm2(world * 0.14) - 0.5);
            float crack = (1.0 - smoothstep(0.0, 0.036, cN)) * smoothstep(0.85, 2.4, scale) * 0.18;
            rgb = mix(rgb, parched * half(1.0 - crack), min(0.78h, half(weather.g * 0.56) * strength));
        }
        if (weather.b > 0.005) {
            half3 wet = rgb * half3(0.79h, 0.85h, 0.91h) + half3(-0.012h, 0.006h, 0.020h);
            rgb = mix(rgb, wet, min(0.68h, half(weather.b * 0.48) * strength));
        }
        if (weather.a < -0.005) {
            rgb = mix(rgb, half3(lum * 0.86h, lum * 0.90h, lum * 0.77h), min(0.65h, half(-weather.a * 0.46) * strength));
        } else if (weather.a > 0.005) {
            rgb = mix(rgb, rgb * half3(1.07h, 1.03h, 0.88h) + half3(0.032h, 0.024h, -0.006h), min(0.60h, half(weather.a * 0.40) * strength));
        }
        float wShad = weatherShadow(world, weather, u);
        if (wShad > 0.0005) rgb *= half(1.0 - wShad);
        return float3(clamp(inMoonlightHalf(rgb, half(u.landTint.w), 0.0h), 0.0h, 1.0h));
    }

    fragment float4 landFragment(LandOut in [[stage_in]], constant Uniforms& u [[buffer(2)]], texture2d<float> field [[texture(7)]], texture2d<float> reliefAtlas [[texture(8)]],
                                 texture2d<float> coverAtlas [[texture(9)]], texture2d<float> drifts [[texture(10)]], texture2d<float> coastAtlas [[texture(11)]]) {
        half3 rgb = mapMineralDye(in.color.rgb, u);
        half lum = dot(rgb, half3(0.299h, 0.587h, 0.114h));
        float4 weather = localWeather(in.world, u, field);
        float seasonal = u.seasonWeights.x * u.lighting;
        float2 mapUV = in.world / float2(max(1.0, u.mapWidth), max(1.0, u.mapHeight));
        bool reliefReady = u.weatherState.y > 0.5;
        bool drawRelief = reliefReady && u.fxParams2.z > 0.5 && u.lighting > 0.01 && u.fxParams.x > 0.05;
        float4 groundRelief = float4(1.0, 1.0, 1.0, 0.0);
        if (drawRelief || (reliefReady && (weather.r > 0.005 || seasonal > 0.02 || u.snowState.x >= 0.0))) {
            constexpr sampler hSampler(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
            groundRelief = reliefAtlas.sample(hSampler, mapUV);
        }
        if (u.lighting > 0.01) {
            float k = u.lighting;
            float highland = smoothstep(0.10, 0.68, groundRelief.a);
            float ledgeWeight = 0.0, ledgeFootprint = 0.0;
            if (drawRelief) {
                // Red/blue encode warm NW exposed slopes and cool SE sheltered valleys.
                // Trilinear mipmaps keep mountain ranges crisp far-out and smooth close-up.
                float aspect = smoothstep(-0.045, 0.060, groundRelief.r - groundRelief.b);
                // Near the ground favour the baked hillshade over paper
                // grain. No extra texture fetch or geometry for each zoom.
                float landform = smoothstep(3.5, 13.0, in.scale) * smoothstep(0.02, 0.48, groundRelief.a);
                float ridgeShade = clamp((groundRelief.g - mix(0.76, 0.84, landform)) *
                                         (1.65 + 0.65 * landform), -0.26 - 0.08 * landform, 0.20 + 0.05 * landform);
                // Follow surveyed elevation, even on maps with no biome atlas.
                // Suppress level plateaus and subpixel terraces. Use the
                // unwrapped height for derivatives so a crest never flashes.
                if (in.scale > 6.0) {
                    float strata = groundRelief.a * 16.0;
                    float footprint = fwidth(strata);
                    float incline = smoothstep(0.012,0.12,footprint*in.scale);
                    float resolve = 1.0-smoothstep(0.11,0.32,footprint);
                    float phase = fract(strata)-0.5;
                    float lip = 1.0-smoothstep(0.025,0.14+footprint,abs(phase));
                    float shoulder = 1.0-smoothstep(0.035,0.19+footprint,abs(fract(strata-0.17)-0.5));
                    float focus = smoothstep(6.0,13.0,in.scale)*highland;
                    float layers = focus*incline*resolve;
                    // Feather bedding into NW-facing shoulders and SE-facing hollows.
                    // Relief follows the existing survey; plateaus stay free of symbols.
                    float exposed = smoothstep(0.18,0.82,aspect);
                    float broken = smoothstep(0.025,0.20,abs(groundRelief.g-0.81));
                    ridgeShade += layers * (0.49+0.51*broken) *
                        ((0.032+0.060*exposed)*shoulder - (0.106-0.070*exposed)*lip);
                    // The baked slope still identifies the two sides of a
                    // ridge where the integer elevation is locally flat.
                    // Keep the rock strata tied to changes in real height.
                    float face = focus*landform;
                    ridgeShade += face * (exposed-0.5) * (0.11*incline+0.09*broken);
                    ledgeWeight = layers * smoothstep(0.42,0.82,highland) * (0.64+0.36*broken);
                    ledgeFootprint = footprint;
                }
                float landWeight = mix(0.82, 1.0, u.pad2) * k * clamp(u.fxParams.x, 0.0, 1.45);
                half3 warmth = mix(half3(0.870h, 0.932h, 1.045h), half3(1.105h, 1.050h, 0.942h), half(aspect));
                float reliefWeight = landWeight * (0.54 + 0.46 * highland);
                rgb *= mix(half3(1.0h), warmth, half(reliefWeight));
                rgb *= half(1.0 + ridgeShade * reliefWeight);
                if (in.scale < 2.85 && u.fxParams2.z > 1.5) {
                    constexpr sampler coastFilter(coord::normalized, address::clamp_to_edge, filter::linear);
                    float2 coast = waterShore(coastAtlas.sample(coastFilter, mapUV, level(0.0)).a, u.fxParams2.z);
                    float lowCoast = smoothstep(0.55, 0.98, coast.x) * (1.0 - coast.y) * (1.0 - smoothstep(0.02, 0.16, groundRelief.a));
                    rgb *= half(1.0 - 0.065 * lowCoast * (1.0 - smoothstep(1.15, 2.85, in.scale)) * landWeight);
                }
            }
            rgb *= half3(studioLight(mapUV, k * 0.90));
            // 极轻微非周期宣纸纤维起伏，消除中远景大面积平涂塑料感
            float macroTooth = (fbm2(in.world * 0.048) - 0.5) * 0.036;
            rgb *= half(1.0 + macroTooth * k);

            // Keep grain continuous across province, triangle and tile boundaries.
            float tactZoom = smoothstep(1.15, 2.85, in.scale);
            if (tactZoom > 0.01) {
                float fineTooth = (fbm2(in.world * 0.19) - 0.5) * mix(0.034, 0.058, u.pad2);
                rgb *= half(1.0 + fineTooth * tactZoom);

                if (in.scale > 2.2 && u.fxParams2.z > 0.5) {
                    // Continuous world-locked ground substrate & biome material from mid-zoom onward.
                    float rockFace = drawRelief ? highland * smoothstep(5.0, 13.0, in.scale) : 0.0;
                    float reliefZoom = smoothstep(2.2, 14.0, in.scale) * k *
                                       (1.0 - 0.36 * highland * smoothstep(5.0, 13.0, in.scale))
                                       * (1.0 - 0.58 * rockFace);
                    float2 ground = in.world;
                    float earth = fbm2(ground * 0.63 + fineTooth * 6.0);
                    float fleck = surfaceGrain(ground * float2(2.7, 3.45) + earth * 1.6, u.lightGrain);
                    float vein = 1.0 - smoothstep(0.012, 0.11, abs(earth + fleck * 0.085 - 0.43));
                    float mineral = smoothstep(0.31, 0.75, earth + 0.24 * fleck);
                    rgb *= half(1.0 + ((earth - 0.49) * 0.135 + (fleck - 0.49) * 0.112 - 0.034 * vein) * reliefZoom);
                    rgb += half((mineral - 0.5) * reliefZoom) * half3(0.046h, 0.026h, -0.022h);
                    if (u.seaTint.w > 0.0 && in.scale > 2.6) {
                        constexpr sampler coverSampler(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
                        float4 cover = coverAtlas.sample(coverSampler, mapUV);
                        half gain = half(smoothstep(2.6, 13.5, in.scale) * k * mix(0.54, 1.0, u.pad2)
                                         * (1.0 - 0.46*rockFace));
                        float2 seeded = ground + u.seaTint.w * float2(0.73, -1.21);
                        rgb = groundMaterial(rgb, seeded, cover, earth, fleck, highland, weather, seasonal, gain);
                    }
                    if (drawRelief && highland > 0.42) {
                        // The crest and its cast shadow share a contour. Break
                        // both with the existing world-space grain, so they stay
                        // registered while the camera turns or crosses a tile.
                        if (ledgeWeight > 0.001) {
                            float layer = fract(groundRelief.a*16.0 + (earth-0.5)*0.24) - 0.5;
                            float band = smoothstep(0.20,0.59,earth*0.82 + fleck*0.18);
                            float cap = 1.0-smoothstep(0.02,0.12+ledgeFootprint,abs(layer-0.085));
                            float foot = 1.0-smoothstep(0.045,0.18+ledgeFootprint,abs(layer+0.068));
                            float weight = ledgeWeight * band * k * saturate(u.fxParams.x) * mix(0.61,1.0,u.pad2);
                            // Use the already sampled strata for a warmer
                            // exposed ledge and a cooler talus apron below.
                            float cliff = smoothstep(0.085,0.22,abs(groundRelief.g-0.81));
                            float talus = (1.0-cliff)*smoothstep(0.28,0.72,fleck);
                            rgb *= half(1.0 + weight*((0.23+0.11*cliff)*cap - (0.25+0.09*cliff)*foot));
                            if (u.lightGrain < 0.5) {
                                float joint = rockFracture(earth,fleck,cap,max(ledgeFootprint,1.0/in.scale));
                                rgb *= half(1.0 + weight*joint);
                            }
                            rgb += half3(0.028h,0.012h,-0.018h)*half(weight*(cap-1.3*talus));
                        }
                    } else if (in.scale > 10.0 && u.lightGrain < 0.5) {
                        // Keep the high-frequency tooth and furrows on low ground only.
                        float lowland = drawRelief ? 1.0 - smoothstep(0.20, 0.42, highland) : 1.0;
                        float nearZoom = smoothstep(10.0, 26.0, in.scale) * k * (1.0 - 0.65 * rockFace) * lowland;
                        float pebble = vnoise(ground * float2(13.5, 16.2) + fleck * 2.4) - 0.5;
                        float furrow = sin(dot(ground, float2(7.8, -5.4)) + earth * 5.2) * 0.5;
                        float micro = (pebble * 0.095 + furrow * 0.022 * (1.0 - highland)) * nearZoom;
                        rgb *= half(1.0 + micro);
                    }
                }
            }

        }
        float3 base = mapSeasonFinish(rgb,lum,in.world,in.scale,mapUV,groundRelief,weather,u,drifts);
        if (u.halfWidth > 0.0) {
            // Match the UNorm land write before the old destination-color blend.
            base = rint(base * 255.0) * (1.0 / 255.0) * reliefMultiplier(groundRelief.rgb, u.halfWidth);
        }
        return float4(base, in.color.a);
    }

    vertex LandOut fadeVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]], const device float4* colors [[buffer(1)]],
                              constant Uniforms& u [[buffer(2)]], const device float4* previous [[buffer(3)]], constant float2& clock [[buffer(4)]],
                              const device uchar4* terrain [[buffer(5)]]) {
        float4 p = previous[id];
        float x = clamp((clock.x - p.a) / clock.y, 0.0, 1.0);
        x = x * x * (3.0 - 2.0 * x);
        float2 w = positions[id];
        LandOut o; o.position = clip(w, u, float2(0.0)); o.color = landscapeColor(float4(mix(p.rgb, colors[id].rgb, x), colors[id].a), terrain, id, u.pad3); o.world = w; o.scale = u.scale; return o;
    }

    struct RevealOut { float4 position [[position]]; float4 color; float4 terrain; float2 world; float2 field; };
    vertex RevealOut revealVertex(uint id [[vertex_id]], const device float2* positions [[buffer(0)]], const device float4* colors [[buffer(1)]],
                                  constant Uniforms& u [[buffer(2)]], const device float4* terrain [[buffer(3)]], const device float2* fields [[buffer(4)]]) {
        RevealOut o; o.position = clip(positions[id], u, float2(0.0));
        o.color = colors[id]; o.terrain = terrain[id]; o.world = positions[id]; o.field = fields[id];
        return o;
    }
    fragment float4 revealFragment(RevealOut in [[stage_in]], constant float4& r [[buffer(0)]],
                                   constant float& radius [[buffer(1)]], constant Uniforms& u [[buffer(2)]]) {
        // Fixed in world space. Ink picks up the paper grain without swimming as the camera settles.
        float t = clamp(r.w, 0.0, 1.0);
        float3 pigment = in.color.rgb;
        if (t > 0.46) {
            // Ease the dried wash into the same mineral, studio and night
            // lighting as the world. Do not flash raw RGB on the last frame.
            float2 mapUV = in.world / max(float2(u.mapWidth,u.mapHeight),float2(1.0));
            half3 dry = mapMineralDye(pigment,u);
            if (u.lighting > 0.01) dry *= half3(studioLight(mapUV,u.lighting*0.90));
            dry = inMoonlightHalf(dry,half(u.landTint.w),0.0h);
            pigment = mix(pigment,float3(saturate(dry)),smoothstep(0.46,0.915,t));
        }
        if (t >= 0.935) return float4(pigment, 1.0);
        float heightRank = saturate(in.field.x);
        float reach = saturate(in.field.y);
        float fibre = fbm2(in.world * float2(0.078,0.111)) - 0.5;
        float coast = 0.024 + 0.19*heightRank + fibre*0.046;
        float relief = smoothstep(coast,coast+0.13,t);
        float luma = dot(in.terrain.rgb,float3(0.299,0.587,0.114));
        float3 primer = mix(r.rgb,float3(luma),0.20) * (1.0+fibre*0.048);
        float3 sketch = mix(float3(luma),in.terrain.rgb,0.50);
        float3 ground = mix(primer,sketch,relief);
        // Keep the origin at the capital. Vary just the rim with the map's
        // fibres, and retire the wet band completely before the final handoff.
        float edge = radius-reach + fibre * 0.109 * smoothstep(0.0,0.12,reach);
        float wet = smoothstep(-0.047,0.039,edge);
        float wick = smoothstep(-0.076,-0.044,edge)*(1.0-wet);
        float pool = wet*(1.0-wet);
        float3 rgb = mix(ground,pigment,wet)*(1.0-0.48*pool-0.068*wick);
        rgb += float3(0.023,0.019,0.012)*wick;
        return float4(rgb, 1.0);
    }

    vertex FlatOut flatVertex(uint id [[vertex_id]], const device float2* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        FlatOut o; o.position = clip(v[id], u, float2(0.0)); return o;
    }
    fragment float4 flatFragment(FlatOut in [[stage_in]], constant float4& color [[buffer(0)]]) { return color; }

    vertex QuadOut quadVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]], constant QuadUniforms& q [[buffer(3)]]) {
        const float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1) };
        QuadOut o; float2 c = corners[id]; o.position = clip(q.origin + c * q.size, u, float2(0.0)); o.uv = c; return o;
    }

    // 宋画青绿海图着色器（纯解析零噪声）：青碧浅海大陆架 + 双波法线日照波光 + 铜版细浪刻纹 + 近岸微沫 + 冬日北洋寒冰
    vertex SeaOut seaVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]], constant QuadUniforms& q [[buffer(3)]]) {
        const float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(0, 1), float2(1, 0), float2(1, 1) };
        float2 c = corners[id];
        float2 w = q.origin + c * q.size;
        SeaOut o;
        o.position = clip(w, u, float2(0.0));
        o.position.z = u.seaDepthBias;
        o.uv = c;
        o.world = w;
        o.scale = u.scale;
        o.slope = float2(0.0);
        return o;
    }
    // SeaSurface.pack folds 0...104 (sea) and 255...151 (lake) around
    // the shallowest point. A filtered sample between the two stays still.
    // x = shore proximity, y = enclosed water weight, in both shader stages.
    static float2 waterShore(float alpha, float mode) {
        if (mode > 2.5) {
            float bank = saturate(min(alpha, 1.0 - alpha) * (255.0 / 104.0));
            return float2(bank, smoothstep(0.435, 0.565, alpha));
        }
        return float2(mode > 1.5 ? alpha : 0.0, 0.0);
    }

    vertex SeaOut waterVertex(uint id [[vertex_id]], constant Uniforms& u [[buffer(2)]],
                              constant QuadUniforms& q [[buffer(3)]], constant float4& grid [[buffer(4)]],
                              texture2d<float> chart [[texture(0)]]) {
        const float2 corners[6] = {float2(0,0),float2(1,0),float2(0,1),float2(0,1),float2(1,0),float2(1,1)};
        float2 v = corners[id%6u];
        float2 w = v * q.size;
        float height = 0.0;
        float2 tilt = float2(0.0);
        if (grid.z >= 1.0 && u.fxParams2.z > 1.5) {
            uint cell = id/6u, columns = uint(grid.z);
            float2 lattice = grid.xy + float2(float(cell%columns),float(cell/columns)) + v;
            w = min(lattice * grid.w, q.size);
            constexpr sampler shoreFilter(coord::normalized, address::clamp_to_edge, filter::linear);
            float mask = chart.sample(shoreFilter,w/q.size,level(0.0)).a;
            float2 shore = waterShore(mask, u.fxParams2.z);
            float2 end = min(w,q.size-w);
            float strength = (1.0-smoothstep(0.035,0.54,shore.x))*smoothstep(0.0,2.0,min(end.x,end.y));
            strength *= smoothstep(12.0,21.0,u.scale);
            // A sheltered basin carries lower, slower crests. Use the same
            // frequencies for displacement and its analytic surface slope.
            float lake = shore.y;
            strength *= 1.0 - 0.56*lake;
            float2 k = mix(float2(0.49,0.74),float2(0.55,0.88),lake);
            float2 crossK = mix(float2(-0.67,0.31),float2(-0.81,0.36),lake);
            float clock = u.fxParams2.w;
            float a = dot(k,w) - mix(0.73,0.36,lake)*clock;
            float b = dot(crossK,w) - mix(0.53,0.27,lake)*clock;
            height = strength * (0.061*sin(a)+0.032*sin(b));
            tilt = strength * (0.061*k*cos(a)+0.032*crossK*cos(b));
        }
        SeaOut o;
        o.position = clip(w,u,float2(0.0,-height*u.cameraBasis.w*u.scale));
        o.position.z = u.seaDepthBias;
        o.uv = w/q.size;
        o.world = w;
        o.scale = u.scale;
        o.slope = tilt;
        return o;
    }
    fragment float4 seaFragment(SeaOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]], texture2d<float> field [[texture(7)]]) {
        float4 chart = t.sample(s, in.uv);
        half3 base = half3(chart.rgb);
        float detail = clamp((in.scale - 0.28) / 1.10, 0.0, 1.0);
        float closeZoom = clamp((in.scale - 0.85) / 1.85, 0.0, 1.0);
        float2 w = in.world;
        float tm = u.fxParams2.w;
        float lum = float(dot(base, half3(0.299h, 0.587h, 0.114h)));
        float seaLight = smoothstep(0.14, 0.56, lum);
        float shallowMask = smoothstep(0.40, 0.78, lum);
        float2 shore = waterShore(chart.a, u.fxParams2.z);
        float bank = shore.x, lake = shore.y;

        // v39.2.7+ 博物馆静雅矿物海色：深海沉稳青岩靛 ↔ 浅海温润陆棚碧青，增强远近景海盆纵深感
        half3 shallowTint = half3(0.944h, 1.104h, 1.078h);
        half3 deepTint = half3(0.765h, 0.855h, 0.994h);
        half3 rgb = base * mix(deepTint, shallowTint, half(shallowMask));
        rgb += half3(0.022h, 0.054h, 0.046h) * half(shallowMask);

        // 精简为 3 道柔和渐隐大陆架等深线 + 淡雅沿岸玉带（受 fxParams.y 等深线开关控制）
        if (u.fxParams.y > 0.5) {
            float fw = max(0.015, fwidth(shallowMask) * 1.65);
            float iso1 = 1.0 - smoothstep(0.0, fw * 1.25, abs(shallowMask - 0.82));
            float iso2 = 1.0 - smoothstep(0.0, fw * 1.40, abs(shallowMask - 0.56));
            float iso3 = 1.0 - smoothstep(0.0, fw * 1.55, abs(shallowMask - 0.28));
            float isoLine = (iso1 * 0.24 + iso2 * 0.15 + iso3 * 0.08) * (1.0 - lake) *
                            (1.0 - 0.74 * smoothstep(8.0, 23.0, in.scale) * smoothstep(0.02, 0.54, bank));
            half3 shelfTint = mix(half3(0.46h, 0.60h, 0.62h), half3(0.87h, 0.93h, 0.91h), half(shallowMask));
            float jadeBelt = smoothstep(0.80, 0.96, shallowMask) * 0.155 * mix(0.58, 1.0, shallowMask);
            rgb = mix(rgb, shelfTint, half(jadeBelt));
            rgb = mix(rgb, shelfTint, half(clamp(isoLine * (0.78 + 0.22 * detail), 0.0, 0.34)));
        }

        // 有机柔缎水纹与克制慢速涌光（以非周期 fbm2 取代重复鱼鳞刻纹与刺眼油光）
        float driftA = fbm2(w * float2(0.036, 0.068) + float2(-tm * 0.045, tm * 0.028));
        float driftB = fbm2(w * float2(0.082, 0.145) + float2(tm * 0.032, -tm * 0.040));
        float swell = (driftA * 0.62 + driftB * 0.38) - 0.5;
        float overviewSea = (1.0 - smoothstep(1.15, 2.85, in.scale)) * (1.0 - lake);
        float2 gridUV = in.uv * float2(12.0, 6.0);
        float2 gridFw = max(fwidth(gridUV) * 1.15, float2(0.003));
        if (overviewSea > 0.005) {
            float2 gridDist = abs(fract(gridUV + 0.5) - 0.5);
            float2 gridLine = 1.0 - smoothstep(float2(0.0), gridFw, gridDist);
            float graticule = max(gridLine.x, gridLine.y) * (1.0 - shallowMask * 0.65) * overviewSea;
            half3 gridTint = mix(half3(0.54h, 0.68h, 0.72h), half3(0.86h, 0.92h, 0.90h), half(seaLight));
            graticule *= mix(0.62, 1.0, seaLight);
            rgb = mix(rgb, gridTint, half(graticule * 0.085));
            rgb += half(swell * 0.026 * overviewSea * (1.0 - shallowMask));
        }
        float fineSatin = 0.0;
        if (closeZoom > 0.0) {
            fineSatin = (fbm2(w * float2(0.18, 0.34) + float2(-tm * 0.06, 0.02)) - 0.5) * closeZoom;
        }
        float shimmerMask = smoothstep(0.12, 0.42, driftA * 0.55 + driftB * 0.45 - 0.25);
        float softGlint = shimmerMask * (0.018 + 0.024 * detail) * u.lighting;
        float surfPulse = shallowMask > 0.55 ? (sin(w.x * 0.09 + w.y * 0.11 - tm * 0.82) * 0.5 + 0.5) * smoothstep(0.55, 0.98, shallowMask) * 0.020 * u.lighting : 0.0;
        rgb += half(swell * (0.024 + 0.020 * detail) + fineSatin * 0.014 + surfPulse);
        rgb += half3(0.97h, 0.95h, 0.89h) * half(softGlint);
        float faceLight = dot(in.slope,float2(0.64,0.77));
        rgb += half3(0.61h,0.83h,0.76h)*half(faceLight)
            + half3(0.075h,0.068h,0.045h)*half(smoothstep(0.036,0.066,faceLight)*shimmerMask);
        half3 basin = half3(0.21h,0.46h,0.46h);
        if (lake > 0.001) {
            basin = mix(half3(0.21h,0.46h,0.46h), half3(0.59h,0.77h,0.66h), half(smoothstep(0.02, 0.98, bank)));
            rgb = mix(rgb, basin + half(fineSatin * 0.026 + swell * 0.035), half(lake * (0.44 + 0.32 * detail)));
        }

        // Two wind scales pulled into mid-zoom so offshore waters shimmer naturally before close-up.
        if (in.scale > 2.4 && u.lighting > 0.01) {
            float nearK = smoothstep(2.4, 14.5, in.scale) * u.lighting;
            float2 fetch = float2(w.x*0.78+w.y*0.63, w.y*0.78-w.x*0.63);
            float chop = fbm2(fetch*float2(0.56,2.45)+float2(swell*1.8,-tm*0.19));
            float ripple = fbm2(fetch*float2(1.68,4.17)+float2(tm*0.16,driftB*1.5-tm*0.28));
            float streak = smoothstep(0.57,0.81,ripple*0.65+chop*0.35+faceLight);
            float sheen = (chop-0.49)*0.102 + (ripple-0.48)*0.076 + streak*0.148;
            rgb += mix(half3(0.73h,0.90h,0.98h),half3(0.78h,0.87h,0.68h),half(lake))*half(nearK*sheen);
            if (lake > 0.0 && in.scale > 5.0) {
                // Broken wind lanes follow the water clock and world position.
                // Reuse the wave field; no extra texture or noise samples.
                float openWater = 1.0 - smoothstep(0.06,0.76,bank);
                float reach = lake * nearK * smoothstep(5.0,15.0,in.scale) * openWater;
                float band = sin(fetch.y*0.48 + 4.2*swell + 1.8*fineSatin - tm*0.13);
                float breeze = smoothstep(-0.52,0.82,band) * smoothstep(0.24,0.61,driftB);
                float gleam = smoothstep(0.003,0.037,faceLight + (ripple-0.5)*0.044);
                rgb = mix(rgb, basin * half(0.89 + 0.10*breeze), half(reach*0.32));
                rgb += half3(0.74h,0.91h,0.81h) * half(reach * (faceLight*0.69 + breeze*gleam*0.085));
            }
            if (bank > 0.38) {
                float bed = smoothstep(0.38,0.97,bank)*nearK;
                rgb = mix(rgb,half3(0.69h,0.66h,0.45h)+half((chop-0.5)*0.14),half(bed*mix(0.12,0.38,lake)));
            }
        }

        // 水色跟随岸线。远处不叠浪，近岸碎白的浪脊向岸边收拢。
        if (u.fxParams2.z > 0.5 && in.scale > 2.0 && (bank > 0.001 || in.scale > 4.0)) {
            float nearView = smoothstep(2.0, 8.0, in.scale);
            // Break up the wash inside the measured shallows. Keep the actual
            // shore and the deep-water endpoint fixed, even as waves advance.
            float bankGrain = vnoise(w * float2(0.49, 0.68)) - 0.5;
            float shoal = 0.0;
            float foam = 0.0;
            if (bank > 0.001) {
                float inlet = bank + bankGrain * bank * (1.0 - bank) * 0.62;
                shoal = smoothstep(0.015, 0.94, inlet);
                half3 shelf = mix(base * half3(0.90h,1.07h,1.02h), half3(0.63h,0.82h,0.76h), 0.52h);
                rgb = mix(rgb, shelf, half(nearView * shoal * 0.56));
                if (in.scale > 12.0 && bank > 0.32 && u.lighting > 0.01) {
                    // The lake bed is fixed to the map, not the animated swell.
                    // Work inside the packed shoreline; never move the water mask.
                    float strand = smoothstep(0.32, 0.91, inlet) * smoothstep(12.0, 26.0, in.scale);
                    float gravel = vnoise(w * float2(3.72, 4.73) + bankGrain * 1.8);
                    float stones = smoothstep(0.54, 0.82, gravel + bankGrain * 0.32);
                    half3 shingle = mix(half3(0.55h, 0.52h, 0.39h), half3(0.84h, 0.79h, 0.66h), half(stones));
                    half3 bedColor = mix(shingle, half3(0.29h, 0.46h, 0.31h), half(lake * smoothstep(0.05, 0.42, bankGrain)));
                    rgb = mix(rgb, bedColor, half(strand * mix(0.20, 0.43, lake) * u.lighting));
                }
                if (lake < 0.999) {
                    float shorePhase = 1.95 * inlet + fineSatin * 0.35 + swell * 0.14 - tm * 0.115;
                    float edge = abs(fract(shorePhase) - 0.5);
                    float line = clamp(fwidth(shorePhase) * 1.2, 0.018, 0.095);
                    foam = (1.0 - smoothstep(0.01, 0.024 + line, edge))
                         * smoothstep(0.10, 0.50, bank) * (1.0 - smoothstep(0.91, 1.0, bank));
                }
            }
            float breakup = smoothstep(-0.18, 0.17, bankGrain * 0.43 + fineSatin + 0.4 * swell);
            float glints = 0.0;
            if (in.scale > 4.0) {
                // Offset short crests in world space, independent of camera rotation.
                float2 q = float2(w.x + 0.19 * w.y, w.y - 0.19 * w.x);
                float phase = q.y * 0.55 + fineSatin * 0.84 + 0.12 * sin(q.x * 0.93 + driftB * 5.0) - tm * 0.092;
                float crest = abs(fract(phase) - 0.5);
                float taper = smoothstep(0.52, 0.97, sin(q.x * 1.67 + floor(phase) * 2.32 + driftA * 8.0));
                float width = clamp(fwidth(phase), 0.021, 0.17);
                glints = (1.0 - smoothstep(0.0, width + 0.013, crest)) * taper
                       * (1.0 - shoal) * smoothstep(4.0, 12.0, in.scale) * (0.32 + 0.68 * breakup);
            }
            float foamMix = nearView * (foam * (0.035 + 0.40 * breakup * breakup) * (1.0 - lake) + glints * (0.24 - 0.16 * lake));
            if (foamMix > 0.0005) {
                rgb = mix(rgb, half3(0.93h,0.97h,0.91h), half(foamMix));
            }
        }

        if (u.lighting > 0.01) {
            float k = u.lighting;
            rgb *= half3(studioLight(in.uv, k * 0.96));
            rgb *= half3(u.seaTint.rgb);
            float wWinter = u.seasonWeights.x;
            if (wWinter > 0.02) {
                float northSea = 1.0 - smoothstep(0.04, 0.54, in.uv.y);
                float iceRim = wWinter * northSea * (0.22 + 0.24 * shallowMask) * k;
                rgb = mix(rgb, half3(0.86h, 0.93h, 0.99h), half(iceRim));
            }
        }
        float4 weather = localWeather(w, u, field);
        float wShad = weatherShadow(w, weather, u);
        if (wShad > 0.0005) rgb *= half(1.0 - wShad);
        if (weather.b > 0.005) {
            rgb += half3(0.28h,0.33h,0.36h) * half(rainContact(w, weather.b, u));
        }
        rgb = inMoonlightHalf(rgb, half(u.landTint.w), 1.0h);
        return float4(float3(clamp(rgb, 0.0h, 1.0h)), 1.0);
    }

    // 8K–16K 真实地球卫星地貌瓦片叠层着色器（v38.9.5：剔除旧版瓦片内预烘蓝色海面/湖泊/旧河道像素，避免与 1:10M 实测矢量河湖叠加成双影）
    fragment float4 reliefTileFragment(SeaOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]], constant float4& crop [[buffer(3)]]) {
        float3 rgb = t.sample(s, crop.xy + in.uv * crop.zw).rgb;
        float waterness = smoothstep(0.015, 0.085, rgb.b - rgb.r);
        float a = clamp(u.alpha, 0.0, 1.0) * (1.0 - waterness);
        if (a <= 0.004) discard_fragment();
        if (u.lighting > 0.01) {
            float2 mapUV = clamp(in.world / float2(max(1.0, u.mapWidth), max(1.0, u.mapHeight)), 0.0, 1.0);
            rgb *= studioLight(mapUV, u.lighting * 0.52);
        }
        return float4(clamp(inMoonlight(rgb, u.landTint.w, 0.0), 0.0, 1.0), a);
    }

    // v39.3.7 GPU Compute 3D MDOW 地形晕渲与等高线正片叠底着色器（配合 landOnlyDepthState 零海域溢出）
    fragment float4 proceduralReliefFragment(SeaOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]], constant Uniforms& u [[buffer(2)]]) {
        return float4(reliefMultiplier(t.sample(s, in.uv).rgb, u.alpha), 1.0);
    }

    // 高倍缩放无缝古宣纸肌理正片叠底：远景单纹理保留古卷明暗，近景渐进混入双尺度无缝宣纸纤维（零糊块、零色偏）
    fragment float4 parchmentFragment(SeaOut in [[stage_in]],
                                      texture2d<float> macroTex [[texture(0)]],
                                      texture2d<float> detailTex [[texture(1)]],
                                      sampler clampS [[sampler(0)]],
                                      sampler repS [[sampler(1)]]) {
        half3 macro = half3(macroTex.sample(clampS, in.uv).rgb);
        float zoom = smoothstep(0.72, 2.55, in.scale);
        if (zoom > 0.005) {
            half3 d1 = half3(detailTex.sample(repS, in.world * (1.0 / 168.0)).rgb);
            half3 d2 = half3(detailTex.sample(repS, in.world * (1.0 / 52.0) + float2(0.37, 0.61)).rgb);
            half f1 = dot(d1, half3(0.299h, 0.587h, 0.114h)) - 0.885h;
            half f2 = dot(d2, half3(0.299h, 0.587h, 0.114h)) - 0.885h;
            half hZoom = half(zoom);
            half fiberDelta = (f1 * 0.62h + f2 * 0.38h) * 0.80h * hZoom;
            half3 cleanMacro = mix(macro, mix(macro, half3(0.955h, 0.936h, 0.896h), 0.42h), hZoom);
            macro = clamp(cleanMacro + fiberDelta, half3(0.0h), half3(1.0h));
        }
        return float4(float3(macro), 1.0);
    }

    // Four disjoint strips cover the complement of the chart, including
    // the corners. Their inner vertices use exactly the map's clip transform.
    vertex ScrollRingOut mountVertex(uint id [[vertex_id]], uint side [[instance_id]],
                                     constant Uniforms& u [[buffer(2)]]) {
        const float2 corners[6] = { float2(0,0), float2(1,0), float2(0,1),
                                    float2(0,1), float2(1,0), float2(1,1) };
        float w = u.mapWidth, h = u.mapHeight;
        float bleed = (2.0 * max(u.viewport.x,u.viewport.y) + 8.0) / u.scale;
        float2 lo = side == 0 ? float2(-bleed,-bleed) : (side == 1 ? float2(w,-bleed) :
                    (side == 2 ? float2(0,-bleed) : float2(0,h)));
        float2 hi = side == 0 ? float2(0,h+bleed) : (side == 1 ? float2(w+bleed,h+bleed) :
                    (side == 2 ? float2(w,0) : float2(w,h+bleed)));
        ScrollRingOut out;
        out.world = select(lo,hi,corners[id] > float2(0.5));
        out.position = clip(out.world,u,float2(0.0));
        out.screenUV = out.position.xy * float2(0.5,-0.5) + 0.5;
        return out;
    }

    static float folioRim(float2 p, float2 size, float2 offset) {
        float2 margin = max(-p + offset, p - size - offset);
        return max(margin.x,margin.y);
    }
    static float folioRule(float d, float radius, float aa) {
        return 1.0 - smoothstep(max(0.0,radius-aa), radius+aa, abs(d));
    }
    static float roundedRim(float2 p, float2 size, float r) {
        float2 halfSize = size * 0.5;
        float rr = min(r, min(halfSize.x, halfSize.y));
        float2 q = abs(p - halfSize) - (halfSize - float2(rr));
        return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - rr;
    }
    fragment float4 mountFragment(ScrollRingOut in [[stage_in]], constant Uniforms& u [[buffer(2)]],
                                   constant float4& b [[buffer(3)]], constant float4& style [[buffer(4)]],
                                   texture2d<float> silk [[texture(0)]], texture2d<float> roller [[texture(1)]],
                                   texture2d<float> corner [[texture(2)]], texture2d<float> backing [[texture(3)]],
                                   constant float2& crop [[buffer(5)]]) {
        float2 p = in.world * u.scale;
        float2 chart = float2(u.mapWidth,u.mapHeight) * u.scale;
        float2 leaf = chart + 2.0*b.xy;
        float2 onLeaf = p + b.xy;
        float aa = clamp(0.48 * length(dfdx(p)),0.14,0.52);
        float outerR = clamp(min(b.x, b.y) * 1.10, 8.0, style.z) * max(b.w, 0.45);
        float rim = roundedRim(onLeaf, leaf, outerR);
        float inset = folioRim(p,chart,float2(0.0));
        bool isDark = style.x > 0.5;
        bool isAtlas = style.y > 0.5;
        float2 q = min(p, chart-p);
        float3 textile = float3(0.0);
        float clothWeight = crop.x > 0.0 ? smoothstep(0.0,0.96,b.z) : 0.0;
        if (clothWeight > 0.0) {
            // Keep the desk still while the scroll slides, tilts and zooms.
            // The same four map-exterior triangles clip the whole backing.
            constexpr sampler backingSampler(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
            float2 uv = (in.screenUV - 0.5) * crop + 0.5;
            textile = backing.sample(backingSampler,uv).rgb;
            if (!isDark) {
                float relief = saturate((dot(textile,float3(0.299,0.587,0.114))-0.072)*3.35);
                float3 paper = isAtlas ? float3(0.903,0.953,0.937) : float3(0.958,0.925,0.858);
                float3 wash = isAtlas ? float3(0.36,0.56,0.55) : float3(0.49,0.48,0.39);
                textile = mix(paper,wash,relief*0.58) + (textile-float3(textile.g))*0.26;
            }
            if (clothWeight >= 1.0 && (q.x <= -1.65*style.w || q.y <= -1.48*style.w)) {
                return float4(textile,1.0);
            }
        }
        float3 deskLow = isDark ? float3(12,13,16) : isAtlas ? float3(200,221,215) : float3(223,215,200);
        float3 deskHigh = isDark ? float3(18,20,25) : isAtlas ? float3(220,236,231) : float3(234,227,213);
        float3 matLow = isDark ? float3(23,26,33) : isAtlas ? float3(231,243,239) : float3(244,239,228);
        float3 matHigh = isDark ? float3(30,34,43) : isAtlas ? float3(241,249,246) : float3(250,246,238);
        float3 metalInk = (isDark ? float3(221,188,125) : isAtlas ? float3(74,133,121) : float3(163,123,66)) / 255.0;
        float light = saturate(1.0 - dot(onLeaf / max(leaf,float2(1.0)), float2(0.32,0.68)));
        float2 grain = (p - chart * 0.5) * 1.45;
        float inkWeight = 1.0 - smoothstep(0.68,1.4,max(length(dfdx(grain)),length(dfdy(grain))));
        float fiber = (hash21(floor(grain)) - 0.5)*inkWeight;
        float strands = hash21(floor(float2(grain.x*0.145,grain.y+grain.x*0.057))) - 0.5;
        float3 sheet = mix(matLow, matHigh, light) / 255.0 + fiber*0.011 + inkWeight*strands*0.006;
        sheet += (isDark ? 0.055 : 0.042) * mix(0.45, 1.0, light) * folioRule(rim + 0.80, 0.28, aa);
        sheet *= 1.0 - 0.024 * folioRule(rim + 1.55, 0.22, aa);
        if (inset < 8.5 && b.z > 0.0 && style.w <= 0.0) {
            float distanceToChart = roundedRim(p, chart, 0.0);
            float2 corner = min(p,chart-p);
            float accent = 1.0-smoothstep(2.0,7.0,max(corner.x,corner.y));
            float inner = folioRule(distanceToChart-1.25,0.27,aa);
            float outer = folioRule(distanceToChart-3.18,0.17+0.08*accent,aa);
            float elbow = accent*folioRule(distanceToChart-5.1,0.26,aa);
            sheet *= 1.0 - 0.10*b.z*exp(-max(0.0,distanceToChart)*0.85);
            sheet = mix(sheet,metalInk,max(inner*0.80,max(outer*0.58,elbow*0.74))*b.z);
        }
        if (rim > -aa) {
            float3 desk = mix(deskLow, deskHigh, light) / 255.0 + fiber*0.009;
            float dOut = max(0.0, rim);
            float shadow = 0.62 * exp(-dOut * 0.28) + 0.38 * exp(-dOut * 0.075);
            desk *= 1.0 - (isDark ? 0.36 : 0.16) * shadow;
            sheet = mix(sheet, desk, smoothstep(-aa,aa,rim));
        }
        // Old rosewood scroll, mounted outside the same four clip edges.
        // Keep the silk's weave at its native aspect and use explicit gradients
        // on the collars so zooming never switches levels at a mirrored join.
        float r = style.w, trim = r * 0.58, cap = r * 0.37;
        sheet = mix(sheet,textile,clothWeight);
        if (b.z > 0.001 && r > 0.0 && q.x > -1.65*r && q.y > -1.48*r) {
            constexpr sampler rollSampler(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
            constexpr sampler silkSampler(coord::normalized, address::mirrored_repeat, filter::linear, mip_filter::linear);
            float2 edge = -q - float2(r,trim);
            float distanceOut = length(max(edge - float2(0.06,0.13)*r,0.0));
            float shadow = exp(-distanceOut/(r*0.14));
            float3 mat = sheet*(1.0 - shadow*0.30);
            float f = 1.0 + q.x/r;
            float v = 1.0 + q.y/trim;
            float detail = max(0.0,log2(256.0 * (aa/0.48) / r));
            if (q.x < 0.0 && f >= -aa/r && q.y > -trim-cap-aa) {
                // Match the old roller's 43.8% wood strip. One continuous light
                // direction for both sides, circular section and inset ferrules.
                float shaft = saturate(f/0.438);
                float across = p.x < 0.0 ? shaft : (1.0-shaft);
                float pin = saturate((-q.y-trim)/cap);
                float eased = shaft+0.049*sin(shaft*6.2831853);
                float uRoll = f < 0.438 ? eased*0.438 : f;
                // The 256 x 1024 original already contains engraved brass caps.
                // The collar and engraving keep their natural aspect. Tile
                // just the plain rosewood between them, mirrored at both ends
                // of each section so the grain never stretches across a realm.
                float total = chart.y + 2.0*(trim+cap);
                float y = p.y+trim+cap;
                float endSpan = min(0.72*r,0.40*total);
                float dist = min(y,total-y);
                float shaftSpan = max(0.01, total - 2.0*endSpan);
                float section = max(0.0, dist-endSpan) / (2.56*r);
                float mirrorY = 1.0 - abs(fract(section*0.5)*2.0 - 1.0);
                float source = 0.18 * saturate(dist/endSpan);
                float along = 0.18 + 0.64*mirrorY;
                if (dist < endSpan) {
                    along = y > 0.5*total ? 1.0-source : source;
                } else {
                    // The two mirrored runs meet at mid-shaft. Ease the last
                    // fraction into the center grain without changing tile count.
                    float center = smoothstep(0.0,min(r,0.5*shaftSpan),abs(y-total*0.5));
                    along = mix(0.5, y > 0.5*total ? 1.0-along : along, center);
                }
                float3 wood;
                if (f <= 0.438) {
                    wood = roller.sample(rollSampler,float2(uRoll,along),level(detail)).rgb;
                } else {
                    float woven = (p.y-0.5*chart.y)/(4.0*r)+0.5;
                    wood = roller.sample(silkSampler,float2(uRoll,woven),level(detail)).rgb;
                }
                float roundness = sqrt(saturate(1.0-pow(abs(shaft*2.0-1.0),2.0)));
                float gloss = exp(-pow(abs(across-0.31)*8.0,2.0));
                float lip = smoothstep(0.416,0.463,f);
                float contact = exp(-abs(f-0.44)*29.0);
                wood *= mix(0.75+0.29*roundness+0.22*gloss,1.0-0.22*contact,lip);
                float collar = 1.0-smoothstep(0.006,0.018,abs(source-0.074));
                wood *= 1.0 + collar * (1.0-lip) * (0.12+0.30*gloss);
                // Recessed binding and twin raised brass fillets. Widths
                // stay antialiased even as the panorama collapses to a thumbnail.
                float nearMount = smoothstep(22.0,52.0,r);
                if (nearMount > 0.0) {
                    float seam = folioRule((f-0.473)*r,0.48,aa);
                    float wire = max(folioRule((f-0.499)*r,0.42,aa),folioRule((f-0.934)*r,0.57,aa));
                    wood *= 1.0 - seam*0.40*nearMount;
                    wood = mix(wood,metalInk*1.18,wire*nearMount*0.72);
                }
                wood *= 1.0-0.28*pin*pin;
                float woodRim = min(f,0.438-f)*r - pin*pin*0.046*r;
                float pinRim = min(woodRim,q.y+trim+cap-(1.0-roundness)*0.09*r);
                float edgeMask = max(min(f*r,q.y+trim),pinRim);
                mat = mix(mat,wood,smoothstep(-aa,aa,edgeMask));
            } else if (q.x >= 0.0 && q.y < 0.0 && v >= -aa/trim) {
                float2 uv = float2(p.x/(trim*5.333333),v+0.019*sin(v*6.2831853));
                float3 cloth = silk.sample(silkSampler,uv,level(detail+0.37)).rgb;
                float edgeLight = 0.87+0.13*sin(v*3.14159)+0.105*exp(-abs(v-0.16)*10.0);
                cloth *= edgeLight * (p.y < 0.0 ? 1.02 : 0.93);
                cloth = mix(cloth,float3(0.91,0.84,0.70),0.71*smoothstep(0.82,0.94,v));
                cloth *= 1.0-0.17*exp(-q.x/(r*0.30))-0.34*smoothstep(0.93,1.0,v);
                float selvedge = folioRule((v-0.12)*trim,0.55,aa);
                float hem = folioRule((v-0.82)*trim,0.38,aa);
                float insetGold = smoothstep(20.0,46.0,r) * max(selvedge,hem);
                cloth = mix(cloth,metalInk*(p.y < 0.0 ? 1.23 : 0.94),insetGold*0.75);
                mat = mix(mat,cloth,smoothstep(-aa,aa,v*trim));
            }
            // The jade boss and pierced arms meet on the fabric, clear of
            // the shaft. The four exterior strips never cover playable land.
            float2 joinUV = (q+float2(0.557*r,trim))/(r*1.24);
            if (all(joinUV >= 0.0) && all(joinUV <= 1.0)) {
                float4 ornament = corner.sample(rollSampler,joinUV,level(detail+0.69));
                float relief = corner.sample(rollSampler,joinUV-float2(0.009,0.016),level(detail+1.4)).a;
                mat *= 1.0 - relief*0.29;
                mat = mix(mat,clamp(ornament.rgb/max(0.001,ornament.a),0.0,1.0),ornament.a*0.96);
            }
            sheet = mix(sheet,mat,b.z);
        }
        return float4(sheet,1.0);
    }

    // v20.0.0（M1-03）：纯 Metal GPU Instanced 军牌管线（64B 16 字节对齐 SpriteInstance，每军团单实例 6 顶点硬件展开，CPU→GPU 上传量直降 6×！）
    struct SpriteInstance {
        float4 centerShift; // xy = world center, zw = screen shift (sprite units)
        float4 tint;        // rgb = tint color, w = fade/state flag
        float4 dirAnim;     // xy = heading dir, z = moveBlend, w = stable phase seed
        float4 sizePad;     // y = stern (1), vessel (0), march (-1 - phase), still (-10)
    };
    struct SpriteOut { float4 position [[position]]; float2 uv; float4 tint; float outline; };
    vertex SpriteOut spriteVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                  const device SpriteInstance* inst [[buffer(0)]],
                                  constant Uniforms& u [[buffer(2)]],
                                  constant float& progress [[buffer(4)]],
                                  constant float& time [[buffer(5)]]) {
        const float2 kCorners[6] = {
            float2(-0.5, -0.5), float2( 0.5, -0.5), float2(-0.5, 0.5),
            float2(-0.5,  0.5), float2( 0.5, -0.5), float2( 0.5, 0.5)
        };
        SpriteInstance s = inst[iid];
        // The 3D placement already covers this badge. Collapse its six
        // vertices before animation and the nine-tap outline fragment pass.
        if (s.sizePad.z > 0.5 && u.scale >= 17.0) {
            SpriteOut hidden;
            hidden.position = float4(0.0,0.0,0.0,1.0);
            hidden.uv = float2(0.0);
            hidden.tint = float4(0.0);
            hidden.outline = 0.0;
            return hidden;
        }
        float2 baseCorner = kCorners[vid % 6];
        float pixels = s.sizePad.x * u.iconZoom;
        float4 tint = s.tint;
        bool fighting = (tint.a > 1.5);
        bool dying = (tint.a < -1.5);
        float sinkY = 0.0;
        float fadeP = clamp(progress, 0.0, 1.0);
        if (dying) {
            float d = -tint.a - 2.0;
            float fadeT = clamp((fadeP - d) / 0.16, 0.0, 1.0);
            tint.a = 1.0 - fadeT;
            sinkY = fadeT * 0.22 * pixels;
        } else if (tint.a < 0.0) {
            tint.a = fadeP;
        } else if (fighting) {
            tint.a = 1.0;
        }
        float2 walk = s.centerShift.xy;
        float2 shift = s.centerShift.zw;
        float2 dir = s.dirAnim.xy;
        // Settle onto the shared 3D anchor during the 11–17x crossfade.
        float spriteWeight = 1.0 - s.sizePad.z * smoothstep(11.0, 17.0, u.scale);
        float moveBlend = clamp(s.dirAnim.z, 0.0, 1.0) * spriteWeight;
        float seed = s.dirAnim.w; // 军团全寿命恒定相位种子（不再随 center 乱跳！）
        float2 corner = baseCorner;
        float2 extraPx = float2(0.0, sinkY);
        if (s.sizePad.y > 0.5) {
            float2 heading = groundDelta(dir, u);
            float2 aft = -heading / max(0.001, length(heading));
            float2 right = float2(aft.y, -aft.x);
            corner = right * baseCorner.x + aft * (baseCorner.y + 0.64);
            tint.a *= moveBlend;
        } else if (fighting && s.sizePad.y > -9.0) {
            float beat = sin(time * 5.2 + seed);
            float lunge = pow(max(0.0, beat), 3.0) - 0.25 * max(0.0, -beat);
            float2 projected = groundDelta(dir, u);
            float2 thrustDir = projected / max(0.001, length(projected));
            // Lean into contact around the planted lower edge. The banner
            // and base stay registered with the selection and troop count.
            float reach = (0.5 - baseCorner.y) * spriteWeight;
            corner += reach * (thrustDir * (lunge * 0.055) + float2(0.0, -abs(lunge) * 0.022));
        } else if (s.dirAnim.z < -0.5) {
            // 港口是静态图钉，不参与军团呼吸、踏步或倾斜动效。
            tint.a *= 1.0 - clamp(u.halfWidth, 0.0, 1.0);
            shift = float2(0.0);
        } else if (!dying && s.sizePad.y > -9.0) {
            if (moveBlend > 0.01 && s.sizePad.y < -0.5) {
                // Use the same projected heading as the trail under a rotated
                // or tilted map. Footfall is driven by travel, not wall time.
                float2 heading = groundDelta(dir, u);
                float2 forward = heading / max(0.001, length(heading));
                float stride = sin((-s.sizePad.y - 1.0) + seed);
                float stepLift = abs(stride) * moveBlend;
                extraPx += forward * (stride * moveBlend * min(1.0, pixels * 0.032)) + float2(0.0, -stepLift * min(1.6, pixels * 0.054));
                float stretchY = 1.0 + (stepLift - 0.5 * moveBlend) * 0.048;
                corner = float2(corner.x / sqrt(max(0.5, stretchY)), corner.y * stretchY);
                float lean = clamp((forward.x * 0.075 + forward.y * 0.030 + stride * 0.036) * moveBlend, -0.14, 0.14);
                float ca = cos(lean), sa = sin(lean);
                corner = float2(corner.x * ca - corner.y * sa, corner.x * sa + corner.y * ca);
            }
        }
        SpriteOut o;
        o.position = clip(walk, u, (corner + shift) * pixels + extraPx);
        o.uv = baseCorner + 0.5;
        tint.a *= spriteWeight;
        o.tint = tint;
        o.outline = s.sizePad.w;
        return o;
    }
    fragment float4 spriteFragment(SpriteOut in [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) {
        float4 p = t.sample(s, in.uv);
        float halo = 0.0;
        // v42.0.7：实心内芯（p.a >= 0.72）处 1-smoothstep(0.32,0.68,p.a) 恒为 0，直接跳过 8 邻域采样，纹理带宽降约 75% 且逐像素完全等价！
        if (in.outline > 0.5 && p.a < 0.72 &&
            in.uv.x > 0.015 && in.uv.x < 0.985 && in.uv.y > 0.015 && in.uv.y < 0.985) {
            float2 stepUV = clamp(max(fwidth(in.uv), float2(0.004)), float2(0.004), float2(0.042)) * 1.32;
            float2 diag = stepUV * 0.72;
            float a1 = t.sample(s, clamp(in.uv + float2( stepUV.x, 0.0), 0.001, 0.999)).a;
            float a2 = t.sample(s, clamp(in.uv + float2(-stepUV.x, 0.0), 0.001, 0.999)).a;
            float a3 = t.sample(s, clamp(in.uv + float2(0.0,  stepUV.y), 0.001, 0.999)).a;
            float a4 = t.sample(s, clamp(in.uv + float2(0.0, -stepUV.y), 0.001, 0.999)).a;
            float a5 = t.sample(s, clamp(in.uv + float2( diag.x,  diag.y), 0.001, 0.999)).a;
            float a6 = t.sample(s, clamp(in.uv + float2(-diag.x,  diag.y), 0.001, 0.999)).a;
            float a7 = t.sample(s, clamp(in.uv + float2( diag.x, -diag.y), 0.001, 0.999)).a;
            float a8 = t.sample(s, clamp(in.uv + float2(-diag.x, -diag.y), 0.001, 0.999)).a;
            float maxN = max(max(max(a1, a2), max(a3, a4)), max(max(a5, a6), max(a7, a8)));
            halo = smoothstep(0.52, 0.86, maxN) * (1.0 - smoothstep(0.32, 0.68, p.a));
        }
        float outAlpha = max(p.a, halo * 0.90);
        if (outAlpha <= 0.01) discard_fragment();
        float lum = p.r / max(p.a, 0.001);
        half lightGrad = half(1.14 - 0.18 * in.uv.y - 0.08 * in.uv.x);
        half3 tintRGB = half3(in.tint.rgb);
        half3 fill = clamp(tintRGB * lightGrad, half3(0.0h), half3(1.0h));
        half3 darkInk = half3(0.09h, 0.075h, 0.06h);
        half3 rim = mix(darkInk, tintRGB, 0.16h);
        half3 body = mix(rim, fill, half(smoothstep(0.38, 0.92, lum)));
        if (in.outline > 0.5) {
            float topRim = smoothstep(0.36, 0.72, p.a) * (1.0 - smoothstep(0.58, 0.88, lum)) * (1.0 - in.uv.y * 0.55);
            body = mix(body, mix(half3(0.95h, 0.89h, 0.74h), fill, 0.35h), half(topRim * 0.28));
        }
        half3 c = mix(darkInk, body, half(smoothstep(0.26, 0.62, p.a)));
        return float4(float3(c), outAlpha * in.tint.a);
    }

    // MARK: - v16.3.0 纯 Metal GPU Instanced 战场/围城/海港封锁/两栖登陆特效管线（单次 Draw Call，零 UIKit CALayer 离屏开销）
    struct GPUFxInstance {
        packed_float2 worldPos;
        packed_float2 extra;
        packed_float4 color;
        packed_float4 params; // x=kind(0 battle,1 siege,2 blockade,3 landing,4 flash), y=radiusPx, z=phase, w=intensity
    };
    struct GPUFxOut {
        float4 position [[position]];
        float2 uv;
        float2 extra;
        float4 color;
        float4 params;
    };
    vertex GPUFxOut gpuFxVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                                const device GPUFxInstance* inst [[buffer(0)]],
                                constant Uniforms& u [[buffer(2)]]) {
        const float2 kQuad[6] = {
            float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
            float2(1.0, -1.0),  float2(1.0, 1.0),  float2(-1.0, 1.0)
        };
        GPUFxInstance fx = inst[iid];
        float2 corner = kQuad[vid % 6];
        float radiusPx = fx.params.y * clamp(u.iconZoom, 0.48, 1.52);
        GPUFxOut o;
        o.position = clip(float2(fx.worldPos), u, corner * radiusPx);
        o.uv = corner;
        o.extra = float2(fx.extra);
        o.color = float4(fx.color);
        if (fx.params.x < 0.5) {
            // 镜头旋转和俯角也会改变交锋轴。只在顶点投影，烟柱保持竖直。
            float2 heading = groundDelta(o.color.xy, u);
            float len2 = dot(heading, heading);
            o.color.xy = len2 > 1e-8 ? heading * rsqrt(len2) : float2(1.0, 0.0);
        }
        o.params = float4(fx.params);
        return o;
    }
    fragment float4 gpuFxFragment(GPUFxOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float2 p = in.uv;
        float r2 = dot(p, p);
        if (r2 > 1.0) discard_fragment();
        float r = sqrt(r2);
        int kind = int(in.params.x + 0.5);
        float phase = in.params.z;
        float intensity = clamp(in.params.w, 0.0, 1.0);
        float tm = u.time;

        if (kind == 0) {
            // v39.0.0 卷曲域扭曲水墨战争硝烟 + 克制暖琥珀火光/飞溅火星；v42.0.7 包络早退跳过羽流外 fbm2 与 pow(,2)
            float isNaval = in.extra.x;
            float scaleW = clamp(in.extra.y, 0.35, 1.0);
            float2 axis = in.color.xy;
            float2 front = float2(dot(p, axis), dot(p, float2(-axis.y, axis.x)));
            if (isNaval > 0.5) {
                p = front;
                float arc1Y = -0.30 * (1.0 - p.x * p.x * 1.9);
                float arc2Y = 0.24 * (1.0 - p.x * p.x * 1.9);
                float xMask = smoothstep(0.74, 0.50, abs(p.x));
                float s1 = (p.x - (-0.62 + fract(tm * 1.12 + phase) * 1.24)) * 10.0;
                float s2 = (p.x - (0.62 - fract(tm * 1.02 + phase * 0.7) * 1.24)) * 10.0;
                float shell1 = exp(-s1 * s1);
                float shell2 = exp(-s2 * s2);
                float dy1 = (p.y - arc1Y) * (1.0 / 0.034);
                float dy2 = (p.y - arc2Y) * (1.0 / 0.034);
                float salvo = (exp(-dy1 * dy1) * (0.24 + 0.76 * shell1)
                             + exp(-dy2 * dy2) * (0.20 + 0.72 * shell2)) * xMask;
                float seaSmokeEnv = exp(-r2 * 3.8);
                float seaSmoke = 0.0;
                if (seaSmokeEnv > 0.01) {
                    float2 sp = float2(p.x - tm * 0.14, p.y + tm * 0.22) * 3.1 + float2(phase, phase * 0.6);
                    seaSmoke = smoothstep(0.36, 0.78, fbm2(sp)) * seaSmokeEnv * 0.42;
                }
                float wp = fract(tm * 0.68 + phase * 0.2);
                float dr = (r - (0.22 + wp * 0.64)) * (1.0 / 0.045);
                float ripple = exp(-dr * dr) * (1.0 - wp) * 0.48;
                half3 rgb = mix(half3(0.84h, 0.88h, 0.90h), half3(1.0h, 0.84h, 0.46h), half(clamp(salvo * 0.85, 0.0, 1.0)));
                float alpha = clamp((seaSmoke + ripple + salvo * 0.76) * intensity, 0.0, 0.86);
                if (alpha < 0.015) discard_fragment();
                return float4(float3(rgb), alpha);
            }
            float rise = clamp((-p.y + 0.48) * (1.0 / 1.38), 0.0, 1.0);
            float windShift = rise * 0.32 + sin(rise * 4.2 - tm * 1.45 + phase) * 0.09 * rise;
            float plumeW = 0.24 + rise * (0.32 + 0.12 * scaleW);
            float dx = (p.x - windShift) / plumeW;
            float plumeEnv = exp(-dx * dx * 1.75) * smoothstep(0.0, 0.20, rise) * smoothstep(1.0, 0.24, rise);
            float smoke = 0.0;
            if (plumeEnv > 0.004) {
                float2 uvCurl = float2(p.x * 2.8 - tm * 0.26, p.y * 2.8 + tm * 0.68) + float2(phase * 1.3, phase * 0.7);
                float2 eddy = float2(fbm2(uvCurl), fbm2(uvCurl + float2(5.2, 1.9))) - 0.5;
                float nSmoke = fbm2(uvCurl * 1.15 + eddy * 1.35);
                smoke = plumeEnv * smoothstep(0.24, 0.72, nSmoke) * (0.42 + 0.20 * scaleW);
            }
            float2 bd = p - float2(0.0, 0.26);
            float baseD2 = dot(bd, bd);
            float scorch = exp(-baseD2 * 8.5) * 0.22;
            float muzzle = exp(-baseD2 * 22.0) * (0.48 + 0.36 * sin(tm * 7.8 + phase) * cos(tm * 4.3 + phase * 0.5)) * scaleW;
            // 两翼沿实际接战轴向中间压进。每轮留出收势间隔。
            float beat = fract(tm * 0.74 + phase);
            float reach = mix(0.69, 0.08, smoothstep(0.04, 0.54, beat));
            float2 strike = float2((abs(front.x) - reach) * 9.5, front.y * 24.0);
            float impact = max(0.0, 1.0 - dot(strike, strike));
            muzzle += impact * smoothstep(0.0, 0.16, beat) * (1.0 - smoothstep(0.55, 0.78, beat));
            float embers = 0.0;
            for (int ei = 0; ei < 3; ei++) {
                float fe = float(ei);
                float et = fract(tm * (0.58 + fe * 0.14) + phase * 0.31 + fe * 0.37);
                float ex = sin(et * 6.0 + fe * 2.1 + phase) * 0.18 + et * 0.26;
                float ey = 0.24 - et * 0.92;
                float2 ed = p - float2(ex, ey);
                embers += exp(-dot(ed, ed) * 420.0) * sin(et * 3.14159);
            }
            half3 smokeRGB = mix(half3(0.18h, 0.15h, 0.13h), half3(0.42h, 0.38h, 0.34h), half(smoothstep(0.08, 0.85, rise)));
            half3 fireRGB = mix(half3(0.76h, 0.26h, 0.13h), half3(0.98h, 0.76h, 0.34h), half(clamp(muzzle + embers, 0.0, 1.0)));
            half3 rgb = mix(smokeRGB, fireRGB, half(clamp(muzzle * 0.85 + embers * 0.95, 0.0, 1.0)));
            float alpha = clamp((scorch + smoke + muzzle * 0.56 + embers * 0.85) * intensity, 0.0, 0.82);
            if (alpha < 0.015) discard_fragment();
            return float4(float3(rgb), alpha);
        }
        if (kind == 1) {
            // v39.0.0 攻城烧城水墨烽烟；v42.0.7 包络早退跳过烟柱外 fbm2 与 pow(,2)
            float progress = clamp(in.extra.x, 0.06, 1.0);
            float blaze = (0.35 + 0.65 * progress) * (0.88 + 0.12 * sin(2.4 * tm + phase));
            float2 groundP = (p - float2(0.0, 0.28)) * float2(0.95, 1.45);
            float scorch = exp(-dot(groundP, groundP) * 5.2) * (0.16 + 0.22 * progress);
            float rise = clamp((-p.y + 0.36) * (1.0 / 1.28), 0.0, 1.0);
            float drift = rise * 0.28 + sin(rise * 3.8 - tm * 1.25 + phase) * 0.08 * rise;
            float wCol = (0.18 + rise * 0.34) * (0.78 + 0.32 * blaze);
            float dxCol = (p.x - drift) / max(0.08, wCol);
            float colMask = exp(-dxCol * dxCol * 1.6) * smoothstep(0.0, 0.18, rise) * smoothstep(1.0, 0.22, rise);
            float smoke = 0.0;
            if (colMask > 0.004) {
                float2 sUV = float2(p.x * 3.2 - tm * 0.22, p.y * 3.2 + tm * 0.74) + float2(phase * 2.1, 1.4);
                float curl = (fbm2(sUV) - 0.5) * 0.32;
                float puff = fbm2(sUV * 1.1 + float2(curl, -curl * 0.6));
                smoke = colMask * smoothstep(0.26, 0.72, puff) * (0.34 + 0.34 * blaze);
            }
            float flame = 0.0;
            if (p.y < 0.34 && p.y > -0.35) {
                for (int fi = 0; fi < 3; fi++) {
                    float ff = float(fi) - 1.0;
                    float fx = ff * 0.16 + sin(tm * (5.2 + float(fi) * 1.1) + phase + ff * 2.0) * 0.045;
                    float fh = (0.30 - abs(ff) * 0.07) * (0.70 + 0.48 * progress) * (0.86 + 0.18 * sin(tm * 6.7 + ff * 3.1 + phase));
                    float fy = clamp((0.30 - p.y) / max(0.08, fh), 0.0, 1.0);
                    float sway = sin(fy * 4.5 - tm * 5.8 + phase + ff) * 0.04 * fy;
                    float fw = (1.0 - fy * 0.85) * 0.115;
                    float fInside = smoothstep(fw * 1.45, fw * 0.25, abs(p.x - fx - sway)) * smoothstep(0.0, 0.12, 0.32 - p.y) * smoothstep(0.0, 0.22, 1.0 - fy);
                    flame = max(flame, fInside * (1.0 - fy * 0.42));
                }
            }
            float spark = 0.0;
            for (int si = 0; si < 3; si++) {
                float fs = float(si);
                float st = fract(tm * (0.48 + fs * 0.12) + phase * 0.4 + fs * 0.33);
                float sx = (fs - 1.0) * 0.14 + st * 0.24 + sin(st * 7.0 + fs + phase) * 0.07;
                float sy = 0.22 - st * 0.85;
                float2 sd = p - float2(sx, sy);
                spark += exp(-dot(sd, sd) * 480.0) * sin(st * 3.14159) * blaze;
            }
            half3 smokeCol = mix(half3(0.17h, 0.14h, 0.12h), half3(0.40h, 0.35h, 0.31h), half(rise * 0.85));
            half3 flameCol = mix(half3(0.76h, 0.22h, 0.12h), half3(0.99h, 0.78h, 0.32h), half(smoothstep(0.18, 0.85, flame)));
            half3 rgb = mix(smokeCol, flameCol, half(clamp(flame * 1.05 + spark, 0.0, 1.0)));
            rgb = mix(rgb, half3(0.20h, 0.16h, 0.13h), half(clamp(scorch * (1.0 - flame), 0.0, 0.55)));
            float alpha = clamp((scorch + smoke + flame * 0.88 + spark * 0.90) * intensity, 0.0, 0.88);
            if (alpha < 0.015) discard_fragment();
            return float4(float3(rgb), alpha);
        }
        if (kind == 2) {
            float ang = atan2(p.y, p.x);
            if (in.extra.x >= 0.5) {
                float dr1 = (r - 0.66) * (1.0 / 0.052);
                float dr2 = (r - 0.66) * (1.0 / 0.095);
                float ringBand = exp(-dr1 * dr1);
                float haloBand = exp(-dr2 * dr2) * 0.34;
                float halfOcc = smoothstep(-0.08, 0.08, sin(ang + 0.4));
                float dashedDef = smoothstep(0.05, 0.35, sin(ang * 10.0));
                float alpha = (ringBand * mix(0.42 * dashedDef, 0.92, halfOcc) + haloBand * halfOcc) * intensity;
                if (alpha < 0.015) discard_fragment();
                half3 occCol = mix(half3(in.color.rgb), half3(0.96h, 0.94h, 0.88h), half(haloBand * 0.45));
                half3 rgb = mix(half3(0.24h, 0.20h, 0.16h), occCol, half(halfOcc));
                return float4(float3(rgb), clamp(alpha, 0.0, 0.88));
            }
            float linkAng = fract((ang + 3.14159265) * (8.0 / 6.2831853));
            float linkSeg = smoothstep(0.14, 0.24, linkAng) * smoothstep(0.86, 0.76, linkAng);
            float da = (linkAng - 0.5) * (1.0 / 0.09);
            float db = (r - 0.68) * (1.0 / 0.065);
            float dc = (r - 0.68) * (1.0 / 0.036);
            float buoyDot = exp(-da * da) * exp(-db * db);
            float chainArc = exp(-dc * dc) * linkSeg;
            float tWave = fract(tm * 0.32 + phase * 0.16);
            float dw = (r - (0.34 + tWave * 0.42)) * (1.0 / 0.032);
            float ripple = exp(-dw * dw) * (1.0 - tWave) * 0.26;
            float alpha = clamp((chainArc * 0.72 + buoyDot * 0.88 + ripple) * intensity, 0.0, 0.84);
            if (alpha < 0.015) discard_fragment();
            half3 chainCol = mix(half3(0.22h, 0.18h, 0.15h), half3(0.66h, 0.20h, 0.15h), 0.55h);
            half3 buoyCol = mix(half3(0.84h, 0.69h, 0.38h), half3(in.color.rgb), 0.45h);
            half3 rgb = mix(chainCol, buoyCol, half(clamp(buoyDot * 1.4, 0.0, 1.0)));
            rgb = mix(half3(0.88h, 0.93h, 0.94h), rgb, half(clamp((chainArc + buoyDot) * 1.4, 0.0, 1.0)));
            return float4(float3(rgb), alpha);
        }
        if (kind == 3) {
            float w1 = fract(tm * 0.85 + phase * 0.2);
            float w2 = fract(w1 + 0.5);
            float d1 = (r - (0.20 + w1 * 0.72)) * (1.0 / 0.055);
            float d2 = (r - (0.20 + w2 * 0.72)) * (1.0 / 0.055);
            float r1 = exp(-d1 * d1) * (1.0 - w1);
            float r2 = exp(-d2 * d2) * (1.0 - w2);
            float fireFlash = in.extra.x * exp(-r2 * 14.0) * (0.55 + 0.45 * sin(tm * 12.0 + phase));
            float alpha = clamp(((r1 + r2) * 0.72 + fireFlash * 0.75) * intensity, 0.0, 0.90);
            if (alpha < 0.015) discard_fragment();
            half3 rgb = mix(half3(0.92h, 0.96h, 1.0h), half3(1.0h, 0.66h, 0.26h), half(clamp(fireFlash, 0.0, 1.0)));
            return float4(float3(rgb), alpha);
        }
        if (kind == 5) {
            float ang = atan2(p.y, p.x);
            float breathe = 0.76 + 0.24 * sin(tm * 3.4 + phase);
            float dash = smoothstep(0.05, 0.42, cos(ang * 12.0 - tm * 1.8 + phase));
            float do1 = (r - 0.74) * (1.0 / 0.085);
            float do2 = (r - 0.74) * (1.0 / 0.040);
            float outerHalo = exp(-do1 * do1) * dash * 0.42;
            float dashLine = exp(-do2 * do2) * dash * 0.94;
            float card = pow(max(0.0, cos(ang * 4.0)), 18.0);
            float dt = (r - 0.56) * (1.0 / 0.075);
            float tick = card * exp(-dt * dt) * 0.72;
            float alpha = clamp((outerHalo + dashLine + tick) * breathe * intensity, 0.0, 0.88);
            if (alpha < 0.015) discard_fragment();
            half3 ivory = half3(0.98h, 0.96h, 0.92h);
            half3 rgb = mix(ivory, half3(in.color.rgb), half(clamp((dashLine + tick) / max(0.001, dashLine + tick + outerHalo), 0.0, 1.0)));
            return float4(float3(rgb), alpha);
        }
        // kind == 4: 战区光爆/易主晕环
        float beat = 0.55 + 0.45 * sin(tm * 4.0 + phase);
        float dh = (r - 0.64) * (1.0 / 0.12);
        float halo = exp(-dh * dh) * 0.65 + exp(-r2 * 4.5) * 0.35;
        float alpha = clamp(halo * beat * intensity, 0.0, 0.75);
        if (alpha < 0.015) discard_fragment();
        return float4(in.color.rgb, alpha);
    }

    // MARK: - v16.3.0 纯 Metal 零缓冲全屏程序化四季大气与天象着色器（彻底告别 CAEmitterLayer 与离屏合成！）
    struct GPUWeatherUniforms {
        float mode;        // 1=spring, 2=summer, 4=autumn, 5=local events only
        float intensity;
        float time;
        float scale;
        float2 viewport;
        float2 wind;
    };
    struct GPUWeatherOut {
        float4 position [[position]];
        float2 uv;
    };
    static float weatherHash21(float2 p) {
        p = fract(p * float2(123.34, 456.21));
        p += dot(p, p + 45.32);
        return fract(p.x * p.y);
    }
    vertex GPUWeatherOut gpuWeatherVertex(uint vid [[vertex_id]]) {
        const float2 kTri[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
        GPUWeatherOut o;
        float2 pos = kTri[vid % 3];
        o.position = float4(pos, 0.0, 1.0);
        o.uv = pos * 0.5 + 0.5;
        o.uv.y = 1.0 - o.uv.y;
        return o;
    }
    static float petalSDF(float2 p, float r) {
        p /= max(0.001, r);
        p.x = abs(p.x);
        float body = length(float2(p.x * 1.15, p.y * 0.78)) - 0.82;
        float notch = length(p - float2(0.0, 0.78)) - 0.30;
        return max(body, -notch);
    }
    static float mapleSDF(float2 p, float r) {
        p /= max(0.001, r);
        float a = atan2(p.y, p.x);
        float rad = length(p);
        float lobes = 0.56 + 0.34 * pow(max(0.0, cos(a * 2.5 - 0.4)), 1.6) * smoothstep(-0.85, 0.45, p.y + 0.35);
        return rad - lobes;
    }
    static float snowflakeMask(float2 dp, float rad, float rot) {
        float d = length(dp);
        if (d > rad * 1.45) return 0.0;
        float ca = cos(rot), sa = sin(rot);
        float2 q = float2(dp.x * ca - dp.y * sa, dp.x * sa + dp.y * ca);
        float a = atan2(q.y, q.x);
        float arm = pow(abs(cos(a * 3.0)), 6.0);
        float core = smoothstep(rad * 0.55, rad * 0.12, d);
        float crystal = smoothstep(rad * (0.62 + 0.52 * arm), rad * 0.20, d);
        float softHalo = exp(-d * d / max(0.5, rad * rad * 0.9)) * 0.38;
        return clamp(core * 0.55 + crystal * 0.65 + softHalo, 0.0, 1.0);
    }
    fragment float4 gpuWeatherFragment(
        GPUWeatherOut in [[stage_in]],
        constant GPUWeatherUniforms& w [[buffer(0)]],
        texture2d<float> field [[texture(7)]],
        constant Uniforms& u [[buffer(2)]]
    ) {
        int m = int(w.mode + 0.5);
        if (m <= 0 || w.intensity <= 0.005) discard_fragment();
        float2 vp = max(float2(64.0), w.viewport);
        float2 px = in.uv * vp;
        float sc = max(0.05, w.scale);
        float4 basis = u.cameraBasis;
        // The rotated map scissor is conservative. Clip against the actual paper before weather noise.
        float2 delta = (in.uv - 0.5) * u.viewport / (u.scale * float2(1.0, basis.z));
        float2 worldPos = u.center + float2(dot(basis.xy, delta), basis.x * delta.y - basis.y * delta.x);
        if (any(worldPos < float2(0.0)) || any(worldPos > float2(u.mapWidth, u.mapHeight))) discard_fragment();
        float tm = w.time;
        float4 localSky = localWeather(worldPos, u, field);
        float rainZone = localSky.b, blizzardZone = localSky.r, heatZone = localSky.g;
        if (m == 5 && max(max(rainZone, blizzardZone), heatZone) < 0.01) discard_fragment();
        float4 acc = float4(0.0);
        float baseInt = clamp(w.intensity, 0.0, 1.45);
        // v42.0.7：循环外一次性预提中心视差位移，消除 6 层循环重复矩阵运算。
        float2 centerParallax = groundDelta(u.center, u) * sc;

        // 1) 潇湘烟雨（3 层世界视差渐细雨丝 + 淡墨云霭）
        if (rainZone > 0.01) {
            float rWeight = rainZone;
            float cloudMist = (0.55 + 0.45 * fbm2((worldPos - float2(-1.8, 0.75) * tm) * 0.015)) * rWeight;
            acc.rgb = float3(0.30, 0.37, 0.42);
            acc.a = clamp(cloudMist * 0.11 * baseInt, 0.0, 0.22);

            float rainAcc = 0.0;
            for (int layer = 0; layer < 3; layer++) {
                float fl = float(layer);
                float parallax = 0.42 + fl * 0.28;
                float2 wpPx = px + centerParallax * parallax;
                float cellW = (layer == 0) ? 34.0 : ((layer == 1) ? 24.0 : 17.0);
                float invCellW = (layer == 0) ? (1.0 / 34.0) : ((layer == 1) ? (1.0 / 24.0) : (1.0 / 17.0));
                float invCellH = (layer == 0) ? (1.0 / 102.0) : ((layer == 1) ? (1.0 / 76.0) : (1.0 / 54.0));
                float tilt = -w.wind.x + fl * 0.04;
                float speedY = 390.0 + fl * 175.0;
                float2 q = float2(wpPx.x + wpPx.y * tilt, wpPx.y - tm * speedY);
                float2 qCell = q * float2(invCellW, invCellH);
                float2 cid = floor(qCell);
                float2 f = qCell - cid;
                float h = weatherHash21(cid + fl * 53.7);
                float thresh = 0.56 - rWeight * 0.20 + fl * 0.06;
                if (h > thresh) {
                    float cx = 0.15 + fract(h * 17.3) * 0.70;
                    float lenFrac = 0.32 + fract(h * 29.1) * 0.44;
                    float headY = 0.15 + fract(h * 7.9) * (0.80 - lenFrac);
                    float tY = (f.y - headY) / max(0.08, lenFrac);
                    if (tY >= 0.0 && tY <= 1.0) {
                        float halfW = (0.38 + (1.0 - fl * 0.22) * 0.42) * (0.35 + 0.65 * tY);
                        float dx = abs(f.x - cx) * cellW;
                        float taper = smoothstep(0.0, 0.28, tY) * smoothstep(1.0, 0.84, tY);
                        rainAcc += smoothstep(halfW + 0.55, halfW * 0.15, dx) * taper * (0.26 - fl * 0.05) * (0.55 + 0.45 * fract(h * 41.3));
                    }
                }
            }
            float ra = clamp(rainAcc * rWeight * baseInt, 0.0, 0.62);
            acc.rgb = mix(acc.rgb, float3(0.86, 0.91, 0.93), clamp(ra / max(0.001, acc.a + ra), 0.0, 1.0));
            acc.a = clamp(acc.a + ra * (1.0 - acc.a), 0.0, 0.68);
        }

        // Falling snow is driven solely by the engine's actual snow zones.
        float snowWeight = blizzardZone;
        if (snowWeight > 0.015) {
            float isStorm = smoothstep(0.35, 0.85, blizzardZone);
            float snowAcc = 0.0;
            for (int layer = 0; layer < 3; layer++) {
                float fl = float(layer);
                float sz = (layer == 0) ? 92.0 : ((layer == 1) ? 64.0 : 44.0);
                float invSz = (layer == 0) ? (1.0 / 92.0) : ((layer == 1) ? (1.0 / 64.0) : (1.0 / 44.0));
                float spd = (32.0 + fl * 18.0) * (1.0 + isStorm * 0.75);
                float windX = (18.0 + fl * 14.0) * (1.0 + isStorm * 1.45);
                float sway = sin(px.y * 0.014 + tm * (1.1 + fl * 0.3) + fl * 2.1) * (14.0 - fl * 3.0);
                float2 q = float2(px.x + sway + tm * windX, px.y - tm * spd) + centerParallax * (0.25 + 0.18 * fl);
                float2 qCell = q * invSz;
                float2 cid = floor(qCell);
                float2 f = qCell - cid - 0.5;
                float h = weatherHash21(cid + fl * 97.3);
                float thresh = 0.74 - snowWeight * 0.28 - isStorm * 0.12;
                if (h > thresh) {
                    float2 off = float2(fract(h * 19.3) - 0.5, fract(h * 41.7) - 0.5) * 0.56;
                    float2 dp = (f - off) * sz;
                    float rad = (layer == 0) ? (3.6 + fract(h * 7.1) * 1.8) : ((layer == 1) ? (2.5 + fract(h * 11.3) * 1.3) : (1.5 + fract(h * 5.7) * 0.9));
                    // 仅在雪花包围圆内评估六角冰晶 atan2/pow/exp，跳过 85% 空白格像素！
                    float bound = rad * 2.15;
                    if (dot(dp, dp) < bound * bound) {
                        float rot = tm * (0.4 + fract(h * 23.1) * 0.6) + h * 6.283;
                        snowAcc += snowflakeMask(dp, rad, rot) * (layer == 0 ? 0.56 : (layer == 1 ? 0.42 : 0.28));
                    }
                }
            }
            float edgeD = min(min(in.uv.x, 1.0 - in.uv.x), min(in.uv.y, 1.0 - in.uv.y));
            float frost = smoothstep(0.18, 0.0, edgeD) * isStorm * 0.08;
            float sa = clamp((snowAcc * snowWeight + frost) * baseInt, 0.0, 0.66);
            acc.rgb = mix(acc.rgb, float3(0.96, 0.97, 0.99), clamp(sa / max(0.001, acc.a + sa), 0.0, 1.0));
            acc.a = clamp(acc.a + sa * (1.0 - acc.a), 0.0, 0.72);
        }

        // 3) 炎热/大旱热浪流岚（扭曲热浪气带 + 稀疏暖赭浮尘）
        if (heatZone > 0.015) {
            float hw = heatZone;
            float shimmer1 = fbm2(worldPos * 0.045 + float2(tm * 0.16, -tm * 0.52));
            float shimmer2 = sin(worldPos.y * 0.24 - tm * 2.8 + shimmer1 * 4.5) * 0.5 + 0.5;
            float mirage = smoothstep(0.45, 0.88, shimmer1) * shimmer2 * 0.11 * hw;
            float2 q = float2(px.x - tm * 28.0 + sin(px.y * 0.015 + tm * 0.8) * 14.0, px.y + tm * 16.0);
            float2 qCell = q * (1.0 / 84.0);
            float2 cid = floor(qCell);
            float2 f = qCell - cid - 0.5;
            float h = weatherHash21(cid + 141.7);
            float dust = 0.0;
            if (h > 0.72) {
                float2 off = float2(fract(h * 17.1) - 0.5, fract(h * 37.9) - 0.5) * 0.55;
                float2 dd = (f - off) * 84.0;
                float d2 = dot(dd, dd);
                if (d2 < 24.0) {
                    dust = exp(-d2 * 0.22) * (0.28 + 0.22 * sin(tm * 2.4 + h * 12.0)) * hw;
                }
            }
            float ha = clamp((mirage + dust) * baseInt, 0.0, 0.34);
            acc.rgb = mix(acc.rgb, float3(0.86, 0.67, 0.40), clamp(ha / max(0.001, acc.a + ha), 0.0, 1.0));
            acc.a = clamp(acc.a + ha * (1.0 - acc.a), 0.0, 0.42);
        }

        // 4) 仲春双瓣樱(1) / 金秋五裂枫(4) / 盛夏清曦(2)：独立 SDF + 立体翻飞透视
        if ((m == 1 || m == 4 || m == 2) && rainZone < 0.55 && blizzardZone < 0.55) {
            float clearM = (1.0 - max(rainZone, blizzardZone) * 0.75) * (m == 2 ? 0.42 : 0.52);
            float foliageAcc = 0.0;
            float3 fCol = (m == 1) ? float3(0.92, 0.68, 0.71) : ((m == 4) ? float3(0.76, 0.31, 0.18) : float3(0.95, 0.87, 0.62));
            for (int layer = 0; layer < 2; layer++) {
                float fl = float(layer);
                float sz = (m == 2) ? (116.0 + fl * 32.0) : (104.0 + fl * 42.0);
                float invSz = 1.0 / sz;
                float dxSpd = (m == 4) ? (22.0 + fl * 12.0) : (16.0 + fl * 9.0);
                float dySpd = (m == 2) ? (8.0 + fl * 5.0) : (22.0 + fl * 12.0);
                float sway = sin(px.y * 0.011 + tm * (0.95 + fl * 0.35) + fl * 3.1) * 20.0;
                float2 q = float2(px.x - tm * dxSpd + sway, px.y - tm * dySpd);
                float2 qCell = q * invSz;
                float2 cid = floor(qCell);
                float2 f = qCell - cid - 0.5;
                float h = weatherHash21(cid + float(m) * 29.3 + fl * 61.1);
                if (h > (m == 2 ? 0.80 : 0.76)) {
                    float2 off = float2(fract(h * 23.1) - 0.5, fract(h * 53.9) - 0.5) * 0.56;
                    float2 dp = (f - off) * sz;
                    if (dot(dp, dp) < 169.0) {
                        if (m == 2) {
                            foliageAcc += exp(-dot(dp, dp) * 0.085) * (0.55 + 0.45 * sin(tm * 2.2 + h * 9.0)) * (0.28 - fl * 0.08);
                        } else {
                            float ang = tm * (1.1 + fract(h * 7.3) * 0.9) + h * 6.283;
                            float ca = cos(ang), sa = sin(ang);
                            float2 rp = float2(dp.x * ca - dp.y * sa, dp.x * sa + dp.y * ca);
                            float flip = 0.42 + 0.58 * abs(cos(tm * 1.8 + h * 11.0));
                            rp.y /= flip;
                            if (m == 1) {
                                float sd = petalSDF(rp, 3.8 + fl * 1.4);
                                foliageAcc += (1.0 - smoothstep(-0.18, 0.25, sd)) * (0.48 - fl * 0.14);
                            } else {
                                float sd = mapleSDF(rp, 4.8 + fl * 1.6);
                                foliageAcc += (1.0 - smoothstep(-0.15, 0.22, sd)) * (0.50 - fl * 0.14);
                            }
                        }
                    }
                }
            }
            float fa = clamp(foliageAcc * clearM * baseInt * 0.72, 0.0, 0.44);
            acc.rgb = mix(acc.rgb, fCol, clamp(fa / max(0.001, acc.a + fa), 0.0, 1.0));
            acc.a = clamp(acc.a + fa * (1.0 - acc.a), 0.0, 0.52);
        }

        if (acc.a < 0.008) discard_fragment();
        return float4(clamp(acc.rgb, 0.0, 1.0), acc.a);
    }

    // MARK: - v37.0.0 Stage C1：GPU 解析抗锯齿国界与海岸线 SDF 着色器（0.25×–180× 全焦段纤毫毕现）
    struct BorderSdfVertex {
        packed_float2 position;
        packed_float2 param; // x = across (stroke: -1..+1, ribbon: 0..1), y = mode (0=stroke, 1=innerRibbon, 2=lake stroke)
        packed_float4 color;
    };
    struct BorderSdfOut {
        float4 position [[position]];
        float2 param;
        float3 corner;
        float4 color;
    };
    vertex BorderSdfOut borderSdfVertex(uint id [[vertex_id]], const device BorderSdfVertex* v [[buffer(0)]], constant Uniforms& u [[buffer(2)]]) {
        BorderSdfVertex bv = v[id];
        BorderSdfOut o;
        // 六顶点依次为 A左、A右、B左、B左、A右、B右。对称描边绕中心限宽；
        // 单侧内晕绕原边限宽。远景保持原大小，放大后平滑趋于 2.6 倍笔宽。
        float2 pos = float2(bv.position);
        o.param = float2(bv.param);
        o.corner = float3(0.0);
        if (u.scale > 1.0) {
            uint slot = id % 6u;
            uint base = id - slot;
            bool atA = slot == 0u || slot == 1u || slot == 4u;
            float2 anchor = float2(v[base + (atA ? 0u : 2u)].position);
            bool lake = o.param.y > 1.5;
            if (o.param.y < 0.5 || lake) {
                float2 opposite = float2(v[base + (atA ? 1u : 5u)].position);
                anchor = 0.5 * (anchor + opposite);
            }
            float extra = u.scale - 1.0;
            float widthScale = 1.0 + extra * rsqrt(1.0 + extra * extra / 2.56);
            if (lake && u.fxParams2.z > 2.5 && u.scale > 5.0) {
                // Project the shared mitre onto the edge pointing away from
                // this corner. Both incident strips obtain the same signed turn.
                float2 other = 0.5 * (float2(v[base + (atA ? 2u : 0u)].position)
                                    + float2(v[base + (atA ? 5u : 1u)].position));
                float2 edge = other - anchor;
                float2 mitre = float2(v[base + (atA ? 0u : 2u)].position) - anchor;
                float angle = dot(edge,mitre) * rsqrt(max(1e-12,dot(edge,edge)*dot(mitre,mitre)));
                float turn = clamp(angle * 0.53, -0.35, 0.35);
                o.corner = atA ? float3(turn,0.0,0.0) : float3(0.0,turn,1.0);
                widthScale *= 1.0 + 0.76*smoothstep(5.0,18.0,u.scale);
            }
            o.position = clip(anchor, u, groundDelta(pos - anchor, u) * widthScale);
        } else {
            o.position = clip(pos, u, float2(0.0));
        }
        o.color = float4(bv.color);
        o.color.a *= u.alpha;
        return o;
    }
    fragment float4 borderSdfFragment(BorderSdfOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float alpha = in.color.a;
        if (in.param.y < 0.5 || in.param.y > 1.5) {
            float wScale = clamp(u.fxParams.w, 0.6, 1.6);
            // 先对带符号距离求导，避免细线两边落在同一像素组时导数抵消。
            float across = in.param.x * (0.92 / 0.52);
            float fw = max(fwidth(across), 0.025);
            float nib = wScale;
            if (in.param.y > 1.5 && u.fxParams2.z > 2.5 && u.scale > 3.8) {
                // Round only the ink peak, never the coastline. Ease back
                // to the surveyed edge within a few screen pixels. Even a
                // minimum-width stroke keeps the original join under its core.
                float focus = smoothstep(5.0,18.0,u.scale);
                float t = in.corner.z;
                float reach = max(0.0001,8.0*fwidth(t));
                float2 weight = 1.0 - smoothstep(float2(0.0),float2(reach),float2(t,1.0-t));
                float bend = dot(in.corner.xy,weight) * min(1.0,wScale);
                across += bend * focus * (0.92/0.52);
                nib *= 1.0 - 0.28*focus;
                fw += 0.29*focus;
                // Let the actual two-sided wet strand carry the near view.
                // With the extra layer off, keep the existing coast weight.
                bool hasLakeBand = u.pad3 == 1.0 || u.pad3 == 3.0;
                alpha *= 1.0 - (hasLakeBand ? 0.79*lakeStrandCoverage(u.scale) : 0.25*focus);
            } else if (in.param.y < 0.5 && u.pad3 > 1.5) {
                // Only the coast draw carries the sea bit. Province lines,
                // frontiers and the old distant chart keep their full ink.
                float focus = smoothstep(5.0,16.0,u.scale);
                alpha *= 1.0 - 0.98*focus;
                nib *= 1.0 - 0.27*focus;
            }
            float cov = min(clamp((nib - abs(across)) / fw + 0.5, 0.0, 1.0), 2.0 * nib / fw);
            alpha *= cov * clamp(0.72 + 0.28 * wScale, 0.72, 1.22);
        } else {
            float haloK = clamp(u.fxParams2.x, 0.0, 1.6);
            float t = clamp(in.param.x, 0.0, 1.0);
            float fw = max(fwidth(t) * 1.15, 0.015);
            float edgeIn = smoothstep(0.0, fw, t);
            float falloff = (1.0 - t) * (1.0 - t * 0.65);
            alpha *= edgeIn * falloff * haloK;
        }
        alpha = clamp(alpha, 0.0, 1.0);
        if (alpha < 0.004) discard_fragment();
        return float4(in.color.rgb, alpha);
    }

    // MARK: - v37.0.0 Stage C2：GPU Instanced 解析 SDF 地标（要塞/海港/圣地/奇观/古迹单次实例化绘制，130× 显存瘦身）
    struct GPULandmarkInstance {
        float2 worldPos;
        float radius;
        float kind;   // 0=fort, 1=port, 2=holy, 3=wonder, 4=ruin
        float2 offset;
        float2 reserved;
    };
    struct GPULandmarkOut {
        float4 position [[position]];
        float2 uv; // [-1, 1]
        float kind;
        float4 color;
    };
    static float lmSdBox(float2 p, float2 b) {
        float2 d = abs(p) - b;
        return length(max(d, float2(0.0))) + min(max(d.x, d.y), 0.0);
    }
    static float lmSdSeg(float2 p, float2 a, float2 b) {
        float2 pa = p - a, ba = b - a;
        float h = clamp(dot(pa, ba) / max(1e-6, dot(ba, ba)), 0.0, 1.0);
        return length(pa - ba * h);
    }
    static float lmSdTri(float2 p, float2 p0, float2 p1, float2 p2) {
        float2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
        float2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
        float2 pq0 = v0 - e0 * clamp(dot(v0, e0) / max(1e-6, dot(e0, e0)), 0.0, 1.0);
        float2 pq1 = v1 - e1 * clamp(dot(v1, e1) / max(1e-6, dot(e1, e1)), 0.0, 1.0);
        float2 pq2 = v2 - e2 * clamp(dot(v2, e2) / max(1e-6, dot(e2, e2)), 0.0, 1.0);
        float s = (e0.x * e2.y - e0.y * e2.x) >= 0.0 ? 1.0 : -1.0;
        float2 d = min(min(float2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
                           float2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
                           float2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
        return -sqrt(d.x) * (d.y >= 0.0 ? 1.0 : -1.0);
    }
    static float4 lmOver(float4 dst, float3 rgb, float a) {
        float sa = clamp(a, 0.0, 1.0);
        float outA = sa + dst.a * (1.0 - sa);
        float3 outRGB = outA > 1e-4 ? (rgb * sa + dst.rgb * dst.a * (1.0 - sa)) / outA : dst.rgb;
        return float4(outRGB, outA);
    }
    vertex GPULandmarkOut gpuLandmarkVertex(
        uint vid [[vertex_id]],
        uint iid [[instance_id]],
        const device GPULandmarkInstance* insts [[buffer(0)]],
        constant Uniforms& u [[buffer(2)]]
    ) {
        const float2 kLmQuad[6] = {
            float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
            float2(1.0, -1.0),  float2(1.0, 1.0),  float2(-1.0, 1.0)
        };
        GPULandmarkInstance inst = insts[iid];
        float2 corner = kLmQuad[vid % 6];
        // 在屏幕上渐近收束地标大小。随镜头移动的锚点始终是原始世界坐标。
        float extra = max(0.0, u.scale - 2.4);
        float k = min(2.4, u.scale) + extra * rsqrt(1.0 + extra * extra / 3.24);
        float2 delta = (inst.offset + corner * inst.radius) * k;
        GPULandmarkOut o;
        float2 anchor = inst.worldPos + inst.reserved * smoothstep(13.0, 23.0, u.scale);
        o.position = clip(anchor, u, delta);
        o.uv = corner;
        o.kind = inst.kind;
        float portFade = inst.kind == 1.0 ? 1.0 - u.pad3 * smoothstep(11.0, 17.0, u.scale) : 1.0;
        o.color = float4(1.0, 1.0, 1.0, u.alpha * portFade);
        return o;
    }
    fragment float4 gpuLandmarkFragment(GPULandmarkOut in [[stage_in]]) {
        float2 p = in.uv;
        float aa = max(fwidth(p.x) + fwidth(p.y), 0.025) * 0.75;
        int kind = int(in.kind + 0.5);
        float3 shadowC = float3(0.118, 0.078, 0.039);
        float3 inkC = float3(0.18, 0.13, 0.09);
        float3 wallLit = float3(0.95, 0.91, 0.82);
        float3 wallShade = float3(0.76, 0.70, 0.59);
        float3 sealC = float3(0.74, 0.18, 0.14);
        float3 goldC = float3(0.90, 0.70, 0.24);
        float3 goldHi = float3(0.99, 0.92, 0.68);
        float4 col = float4(0.0);

        if (kind == 0) {
            // 要塞堡垒：城垣 + 垛口 + 明暗双面石墙 + 拱门 + 朱印旗帜 + 东南柔影
            float dSh = lmSdBox(p - float2(0.08, 0.22), float2(0.56, 0.40));
            col = lmOver(col, shadowC, (1.0 - smoothstep(-aa, aa * 1.5, dSh)) * 0.28);
            float dKeep = lmSdBox(p - float2(-0.04, 0.14), float2(0.54, 0.38));
            float dM0 = lmSdBox(p - float2(-0.46, -0.32), float2(0.11, 0.11));
            float dM1 = lmSdBox(p - float2(-0.04, -0.32), float2(0.11, 0.11));
            float dM2 = lmSdBox(p - float2(0.38, -0.32), float2(0.11, 0.11));
            float dOuter = min(dKeep, min(dM0, min(dM1, dM2)));
            col = lmOver(col, inkC, 1.0 - smoothstep(-aa, aa, dOuter));
            float dWall = lmSdBox(p - float2(-0.04, 0.14), float2(0.43, 0.28));
            float wallMask = 1.0 - smoothstep(-aa, aa, dWall);
            float3 wRGB = mix(wallLit, wallShade, smoothstep(-0.08, 0.02, p.x));
            col = lmOver(col, wRGB, wallMask);
            float dGate = lmSdBox(p - float2(-0.04, 0.34), float2(0.11, 0.18));
            col = lmOver(col, inkC, 1.0 - smoothstep(-aa, aa, dGate));
            float dPole = lmSdSeg(p, float2(0.32, -0.38), float2(0.32, -0.82)) - 0.036;
            col = lmOver(col, inkC, (1.0 - smoothstep(-aa, aa, dPole)) * 0.95);
            float dFlag = lmSdTri(p, float2(0.33, -0.82), float2(0.74, -0.66), float2(0.33, -0.50));
            col = lmOver(col, sealC, (1.0 - smoothstep(-aa, aa, dFlag)) * 0.96);
        } else if (kind == 1) {
            // 军港锚标：木质栈桥 + 深海藏青/象牙圆徽 + 锚干/横杆/弧爪
            float3 timber = float3(0.46, 0.30, 0.17);
            float3 deck = float3(0.72, 0.56, 0.37);
            float3 navy = float3(0.14, 0.32, 0.48);
            float3 ivory = float3(0.98, 0.96, 0.90);
            float dSh = length(p - float2(0.12, 0.14)) - 0.68;
            col = lmOver(col, shadowC, (1.0 - smoothstep(-aa, aa * 1.5, dSh)) * 0.24);
            float dPier = lmSdBox(p - float2(0.0, 0.44), float2(0.76, 0.15));
            col = lmOver(col, timber, (1.0 - smoothstep(-aa, aa, dPier)) * 0.94);
            float dDeck = lmSdBox(p - float2(0.0, 0.42), float2(0.66, 0.075));
            col = lmOver(col, deck, (1.0 - smoothstep(-aa, aa, dDeck)) * 0.92);
            float dRing = length(p - float2(0.0, -0.05)) - 0.64;
            col = lmOver(col, navy, (1.0 - smoothstep(-aa, aa, dRing)) * 0.94);
            float dInner = length(p - float2(0.0, -0.05)) - 0.49;
            col = lmOver(col, ivory, (1.0 - smoothstep(-aa, aa, dInner)) * 0.96);
            float dStem = lmSdSeg(p, float2(0.0, -0.34), float2(0.0, 0.22)) - 0.068;
            float dBar = lmSdSeg(p, float2(-0.22, -0.16), float2(0.22, -0.16)) - 0.054;
            float2 ap = p - float2(0.0, -0.02);
            float dArc = abs(length(ap) - 0.28) - 0.062;
            dArc = max(dArc, -ap.y - 0.02);
            float dAnchor = min(dStem, min(dBar, dArc));
            col = lmOver(col, navy, (1.0 - smoothstep(-aa, aa, dAnchor)) * 0.96);
        } else if (kind == 2) {
            // 圣地以长明灯识别。圆形墨底、窄金口、灯盏与偏向一侧的火焰共用城标笔色。
            float disc = length(p);
            col = lmOver(col, shadowC, (1.0 - smoothstep(0.54, 0.83, length(p - float2(0.06,0.09)))) * 0.30);
            col = lmOver(col, inkC, 1.0 - smoothstep(0.74 - aa, 0.74 + aa, disc));
            float rim = abs(disc - 0.60) - 0.036;
            col = lmOver(col, goldC, (1.0 - smoothstep(-aa, aa, rim)) * 0.91);
            float bowl = max(length((p - float2(0.0,0.05)) * float2(1.0,1.52)) - 0.36, 0.07 - p.y);
            float foot = lmSdSeg(p, float2(-0.17,0.34), float2(0.17,0.34)) - 0.042;
            col = lmOver(col, goldC, 1.0 - smoothstep(-aa, aa, min(bowl,foot)));
            float fy = clamp((-p.y - 0.01) / 0.48, 0.0, 1.0);
            float fx = p.x - (fy * fy - 0.25) * 0.12;
            float flame = length(float2(fx * (1.0 + fy * 1.5), (p.y + 0.22) * 0.83)) - 0.196;
            col = lmOver(col, goldHi, 1.0 - smoothstep(-aa, aa, flame));
        } else if (kind == 3) {
            // 天下奇观重檐金顶朱柱古阁
            float dSh = length(p - float2(0.12, 0.14)) - 0.76;
            col = lmOver(col, shadowC, (1.0 - smoothstep(-aa, aa * 1.5, dSh)) * 0.24);
            float dHalo = length(p) - 0.92;
            col = lmOver(col, goldHi, (1.0 - smoothstep(-0.35, 0.05, dHalo)) * 0.26);
            float dBaseOut = lmSdBox(p - float2(0.0, 0.34), float2(0.62, 0.13));
            col = lmOver(col, inkC, (1.0 - smoothstep(-aa, aa, dBaseOut)) * 0.96);
            float dBaseIn = lmSdBox(p - float2(0.0, 0.33), float2(0.50, 0.07));
            col = lmOver(col, wallLit, (1.0 - smoothstep(-aa, aa, dBaseIn)) * 0.96);
            float dHall = lmSdBox(p - float2(0.0, 0.02), float2(0.42, 0.22));
            col = lmOver(col, sealC, (1.0 - smoothstep(-aa, aa, dHall)) * 0.96);
            float dEave1Out = lmSdTri(p, float2(-0.74, -0.14), float2(0.0, -0.50), float2(0.74, -0.14));
            col = lmOver(col, inkC, (1.0 - smoothstep(-aa, aa, dEave1Out)) * 0.96);
            float dEave1In = lmSdTri(p, float2(-0.60, -0.18), float2(0.0, -0.44), float2(0.60, -0.18));
            col = lmOver(col, goldC, (1.0 - smoothstep(-aa, aa, dEave1In)) * 0.98);
            float dEave2Out = lmSdTri(p, float2(-0.49, -0.45), float2(0.0, -0.82), float2(0.49, -0.45));
            col = lmOver(col, inkC, (1.0 - smoothstep(-aa, aa, dEave2Out)) * 0.96);
            float dEave2In = lmSdTri(p, float2(-0.36, -0.48), float2(0.0, -0.75), float2(0.36, -0.48));
            col = lmOver(col, goldHi, (1.0 - smoothstep(-aa, aa, dEave2In)) * 0.98);
            float dSpire = length(p - float2(0.0, -0.84)) - 0.13;
            col = lmOver(col, goldC, 1.0 - smoothstep(-aa, aa, dSpire));
        } else {
            // 四海古迹青玉星碑
            float3 bronze = float3(0.58, 0.43, 0.24);
            float3 jade = float3(0.24, 0.56, 0.46);
            float dSh = length(p - float2(0.11, 0.13)) - 0.66;
            col = lmOver(col, shadowC, (1.0 - smoothstep(-aa, aa * 1.5, dSh)) * 0.20);
            float diam = abs(p.x) + abs(p.y);
            col = lmOver(col, inkC, (1.0 - smoothstep(0.74 - aa, 0.74 + aa, diam)) * 0.92);
            col = lmOver(col, bronze, (1.0 - smoothstep(0.56 - aa, 0.56 + aa, diam)) * 0.96);
            float dJade = length(p) - 0.24;
            col = lmOver(col, jade, (1.0 - smoothstep(-aa, aa, dJade)) * 0.98);
        }

        float finalAlpha = col.a * in.color.a;
        if (finalAlpha < 0.006) discard_fragment();
        return float4(col.rgb, finalAlpha);
    }

    // MARK: - v38.5.5 屏幕空间自适应精工行军箭带（任意倍率恒细不挡视角 + 象牙白晕护边 + 流动攻势光纹 + 实心锐利三角箭簇）
    struct GPUArrowVertex {
        packed_float2 worldPos;
        packed_float2 screenDir;
        packed_float2 offsetPx;
        packed_float2 uv; // x = along (0..1 shaft, >=1.5 solid arrowhead), y = across (-1..+1)
        packed_float4 color;
    };
    struct GPUArrowOut {
        float4 position [[position]];
        float2 uv;
        float4 color;
    };
    vertex GPUArrowOut gpuArrowVertex(
        uint id [[vertex_id]],
        const device GPUArrowVertex* v [[buffer(0)]],
        constant Uniforms& u [[buffer(2)]]
    ) {
        GPUArrowVertex av = v[id];
        // Input tangents are in map space. Rotate and foreshorten them with
        // the same projection as the route before expanding the arrowhead.
        float2 tangent = groundDelta(float2(av.screenDir),u);
        float2 dir = tangent * rsqrt(max(1e-10,dot(tangent,tangent)));
        float2 perp = float2(-dir.y, dir.x);
        float2 off = float2(av.offsetPx);
        // 屏幕像素恒宽钳制：远近任意倍率都纤细锐利，绝不随缩放暴涨挡视角！
        float zoomFine = mix(0.86, 1.08, clamp((u.iconZoom - 0.50) / 0.85, 0.0, 1.0));
        float2 pxOffset = (dir * off.x + perp * off.y) * zoomFine;
        GPUArrowOut o;
        o.position = clip(float2(av.worldPos), u, pxOffset);
        o.uv = float2(av.uv);
        o.color = float4(av.color);
        // 超近微操视角自动轻度淡透，让城池与军牌始终清爽可见
        float microFade = 1.0 - smoothstep(14.0, 36.0, u.scale) * 0.44;
        o.color.a *= u.alpha * microFade;
        return o;
    }
    fragment float4 gpuArrowFragment(GPUArrowOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        float uAlong = in.uv.x;
        float3 haloCol = float3(0.976, 0.962, 0.928);
        float3 inkCol = float3(0.13, 0.10, 0.08);
        float3 bodyCol = in.color.rgb;

        if (uAlong >= 1.35) {
            // 实心锐利燕尾三角箭簇（解析双三角 SDF：全边等宽象牙白晕 + 细墨轮廓 + 饱和国色核心，任意倍率无锯齿）
            float2 hp = float2(uAlong - 2.0, in.uv.y);
            float dHead = min(
                lmSdTri(hp, float2(1.05, 0.0), float2(-0.32, 0.62), float2(-0.10, 0.0)),
                lmSdTri(hp, float2(1.05, 0.0), float2(-0.10, 0.0), float2(-0.32, -0.62))
            );
            float aaH = max(fwidth(dHead) * 1.15, 0.025);
            float haloA = 1.0 - smoothstep(0.15 - aaH, 0.15 + aaH, dHead);
            if (haloA <= 0.008) discard_fragment();
            float inkA = 1.0 - smoothstep(0.05 - aaH, 0.05 + aaH, dHead);
            float coreA = 1.0 - smoothstep(-0.02 - aaH, -0.02 + aaH, dHead);
            float3 rgb = mix(haloCol, inkCol, inkA * 0.78);
            rgb = mix(rgb, bodyCol, coreA);
            return float4(rgb, haloA * in.color.a);
        }

        float d = abs(in.uv.y);
        float fw = max(fwidth(d) * 1.15, 0.032);
        float outerMask = 1.0 - smoothstep(1.0 - fw, 1.0 + fw * 0.25, d);
        if (outerMask <= 0.008) discard_fragment();

        // 渐细箭杆：外层象牙白晕 + 细墨护边 + GPU 时间驱动的柔和流动光纹 + 箭尾优雅渐入
        float coreMask = 1.0 - smoothstep(0.58 - fw, 0.64 + fw, d);
        float inkMask = clamp((1.0 - smoothstep(0.70 - fw, 0.76 + fw, d)) - coreMask, 0.0, 1.0);
        float flow = sin(uAlong * 22.0 - u.time * 4.4) * 0.5 + 0.5;
        float3 litBody = mix(bodyCol, mix(bodyCol, float3(1.0, 0.98, 0.92), 0.36), flow * 0.44);
        float tailFade = smoothstep(0.0, 0.15, uAlong);
        float3 rgb = mix(haloCol, inkCol, inkMask * 0.68);
        rgb = mix(rgb, litBody, coreMask);
        float alpha = outerMask * tailFade * in.color.a * mix(0.76, 1.0, max(coreMask, inkMask));
        if (alpha <= 0.008) discard_fragment();
        return float4(rgb, alpha);
    }

    // MARK: - v38.5.5 立体空军 GPU Instanced 着色器（航程刻度圈 + 旋转雷达扫频 + 战机编队曲线掠飞/地面微影/凝结尾迹 + 防空高炮爆闪）
    struct GPUAirInstance {
        packed_float2 p0;      // kind=0: 机场中心; kind=1: 出发机场; kind=2: 未使用
        packed_float2 p1;      // kind=1: 目标战区; kind=2: 目标战区中心
        packed_float4 color;   // 国色 / 制空色
        packed_float4 params;  // x=kind(0=航程雷达圈, 1=出击编队, 2=防空高炮爆闪), y=radarLevel或sortieKind, z=phase, w=intensity
        packed_float4 extra;   // x=superiority(0..1), y=level(1..5), z=worldRadius, w=selectedHighlight(0/1)
    };
    struct GPUAirOut {
        float4 position [[position]];
        float2 uv;
        float4 color;
        float4 params;
        float4 extra;
        float4 arcMeta; // kind=1: x=L(world), y=archRatio, z=scale, w=cycle
        float2 heading;
    };
    static float airPlaneSDF(float2 q, int era, bool isBomber) {
        if (era == 0) {
            float fuselage = lmSdSeg(q, float2(-0.72, 0.0), float2(0.72, 0.0)) - 0.095;
            float topWing = lmSdSeg(q, float2(0.16, -0.84), float2(0.16, 0.84)) - 0.115;
            float lowWing = lmSdSeg(q, float2(-0.08, -0.68), float2(-0.08, 0.68)) - 0.075;
            float tail = lmSdSeg(q, float2(-0.62, -0.30), float2(-0.62, 0.30)) - 0.068;
            return min(min(fuselage, tail), min(topWing, lowWing));
        }
        if (era == 1) {
            if (isBomber) {
                float fuselage = lmSdSeg(q, float2(-0.80, 0.0), float2(0.84, 0.0)) - 0.13;
                float wing = lmSdSeg(q, float2(0.08, -0.98), float2(0.08, 0.98)) - 0.135;
                float engL = lmSdSeg(q, float2(0.04, 0.42), float2(0.32, 0.42)) - 0.075;
                float engR = lmSdSeg(q, float2(0.04, -0.42), float2(0.32, -0.42)) - 0.075;
                float tail = lmSdSeg(q, float2(-0.66, -0.40), float2(-0.66, 0.40)) - 0.082;
                return min(min(fuselage, wing), min(min(engL, engR), tail));
            }
            float fuselage = lmSdSeg(q, float2(-0.74, 0.0), float2(0.78, 0.0)) - 0.105;
            float wingL = lmSdSeg(q, float2(0.14, 0.0), float2(0.02, 0.86)) - 0.115;
            float wingR = lmSdSeg(q, float2(0.14, 0.0), float2(0.02, -0.86)) - 0.115;
            float tail = lmSdSeg(q, float2(-0.60, -0.34), float2(-0.60, 0.34)) - 0.070;
            return min(fuselage, min(min(wingL, wingR), tail));
        }
        float fuselage = lmSdSeg(q, float2(-0.80, 0.0), float2(0.86, 0.0)) - 0.105;
        float wingL = lmSdSeg(q, float2(0.24, 0.0), float2(-0.28, 0.86)) - 0.11;
        float wingR = lmSdSeg(q, float2(0.24, 0.0), float2(-0.28, -0.86)) - 0.11;
        float tailL = lmSdSeg(q, float2(-0.56, 0.0), float2(-0.76, 0.38)) - 0.068;
        float tailR = lmSdSeg(q, float2(-0.56, 0.0), float2(-0.76, -0.38)) - 0.068;
        return min(fuselage, min(min(wingL, wingR), min(tailL, tailR)));
    }
    vertex GPUAirOut gpuAirVertex(
        uint vid [[vertex_id]],
        uint iid [[instance_id]],
        const device GPUAirInstance* inst [[buffer(0)]],
        constant Uniforms& u [[buffer(2)]]
    ) {
        const float2 kQuad[6] = {
            float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0),
            float2(1.0, -1.0),  float2(1.0, 1.0),  float2(-1.0, 1.0)
        };
        GPUAirInstance air = inst[iid];
        float2 corner = kQuad[vid % 6];
        int kind = int(air.params.x + 0.5);
        GPUAirOut o;
        o.color = float4(air.color);
        o.params = float4(air.params);
        o.extra = float4(air.extra);
        o.arcMeta = float4(0.0);
        o.heading = float2(1.0, 0.0);

        if (kind == 0) {
            // 世界空间航程范围圈 + 雷达扫频
            float rW = max(12.0, air.extra.z);
            float2 wPos = float2(air.p0) + corner * rW;
            o.position = clip(wPos, u, float2(0.0));
            o.uv = corner;
            o.arcMeta = float4(rW, u.scale, 0.0, 0.0);
        } else if (kind == 1) {
            // v38.8.7：始终向屏幕上空（-Y）优雅拱起的往返出击航线包围盒（杜绝东飞倒挂下垂与阴影裁剪）
            float2 p0 = float2(air.p0);
            float2 p1 = float2(air.p1);
            float2 d = p1 - p0;
            float L = max(length(d), 1.0);
            float2 fwd = d / L;
            float2 perp = float2(-fwd.y, fwd.x);
            float2 up = (abs(perp.y) >= 0.18)
                ? ((perp.y < 0.0) ? perp : -perp)
                : ((perp.x >= 0.0) ? perp : -perp);
            float archW = min(74.0, max(1.8, L * 0.22));
            float spd = (air.params.y < 0.5) ? 0.16 : ((air.params.y < 1.5) ? 0.13 : 0.105);
            float cyc = fract(u.time * spd + air.params.z * 0.15915);
            bool returning = (cyc >= 0.54);
            float tFly = returning ? 1.0 - (cyc - 0.54) / 0.46 : min(1.0, cyc / 0.50);
            // 转向在顶点阶段算一次，调头时不把机身淡到透明。
            float slope = archW / L * 4.0 * (1.0 - 2.0 * tFly);
            float outAngle = atan(slope);
            float backAngle = atan(slope * 0.46) + 3.14159265;
            float angle = mix(outAngle, backAngle, smoothstep(0.494, 0.546, cyc));
            if (cyc < 0.025 || cyc > 0.975) {
                float atBase = (cyc < 0.025) ? cyc + 1.0 : cyc;
                angle = mix(backAngle, outAngle + 6.2831853, smoothstep(0.975, 1.025, atBase));
            }
            o.heading = float2(cos(angle), sin(angle));
            float padW = 35.0 / max(u.scale, 0.001);
            float beginT = 0.0, endT = 1.0;
            float low = 0.0, high = archW;
            if (air.extra.z < 0.5) {
                // 只画机体和尾迹所在的弧段。长航线近景不再着色一整张包围矩形。
                beginT = max(0.0, tFly - (returning ? 0.0 : 0.26));
                endT = min(1.0, tFly + (returning ? 0.16 : 0.0));
                float a = archW * (returning ? 0.46 : 1.0);
                float h0 = 4.0 * a * beginT * (1.0 - beginT);
                float h1 = 4.0 * a * endT * (1.0 - endT);
                low = min(h0, h1);
                high = (beginT <= 0.5 && endT >= 0.5) ? a : max(h0, h1);
            }
            float along = mix(beginT * L - padW, endT * L + padW, corner.x * 0.5 + 0.5);
            float across = mix(low - padW, high + padW, corner.y * 0.5 + 0.5);
            float2 wPos = p0 + fwd * along + up * across;
            o.position = clip(wPos, u, float2(0.0));
            o.uv = float2(along / L, across / L);
            o.arcMeta = float4(L, archW / L, u.scale, cyc);
            if (air.extra.x >= 0.0) {
                o.params.w *= smoothstep(0.0, 0.55, air.extra.x - u.time);
                if (air.extra.x <= u.time) { o.position = float4(2.0, 2.0, 0.0, 1.0); }
            }
        } else {
            // 目标战区防空高炮烟团与曳光爆闪（屏幕空间定尺）
            float radPx = 28.0 * max(0.75, min(1.35, u.iconZoom));
            float flakLift = smoothstep(8.0, 34.0, u.scale) * 26.0;
            o.position = clip(float2(air.p1), u, corner * radPx + float2(0.0, -flakLift));
            o.uv = corner;
            o.arcMeta = float4(radPx, u.scale, 0.0, 0.0);
        }
        return o;
    }
    fragment float4 gpuAirFragment(GPUAirOut in [[stage_in]], constant Uniforms& u [[buffer(2)]]) {
        int kind = int(in.params.x + 0.5);
        float phase = in.params.z;
        float intensity = clamp(in.params.w, 0.0, 1.0) * u.alpha;
        float tm = u.time;

        if (kind == 0) {
            float2 p = in.uv;
            float r2 = dot(p, p);
            if (r2 > 1.0) discard_fragment();
            float r = sqrt(r2);
            float rPx = max(16.0, in.arcMeta.x * in.arcMeta.y);
            float px = 1.0 / rPx;
            float selected = in.extra.w;
            float radarLvl = in.params.y;
            float sup = clamp(in.extra.x, 0.0, 1.0);

            half3 baseTint = mix(half3(in.color.rgb), half3(0.14h, 0.34h, 0.38h), 0.35h);
            half3 col = baseTint;
            float alpha = mix(0.032, 0.095, selected) * (1.0 - r2 * 0.45);

            float ang = atan2(p.y, p.x);
            float oD = (r - (1.0 - px * 1.4)) / max(px * 1.15, 0.004);
            float outerBand = exp(-oD * oD);
            float dash = smoothstep(-0.10, 0.25, sin(ang * 44.0 + phase));
            alpha += outerBand * mix(0.28, 1.0, dash) * mix(0.46, 0.86, selected);

            float mD = (r - 0.55) / max(px * 0.9, 0.003);
            alpha += exp(-mD * mD) * mix(0.14, 0.34, selected);
            float hD = (r - min(0.12, px * 6.0)) / max(px * 1.1, 0.004);
            float hubRing = exp(-hD * hD);
            float hubDot = 1.0 - smoothstep(px * 2.2, px * 3.4, r);
            col = mix(col, half3(0.98h, 0.96h, 0.90h), half(clamp(hubDot * 0.85, 0.0, 1.0)));
            alpha += (hubRing * 0.58 + hubDot * 0.85) * mix(0.65, 1.0, selected);

            if (radarLvl > 0.5 || selected > 0.5) {
                float sweepAng = fract((ang - tm * 0.85 + phase) * (1.0 / 6.2831853));
                float wedge = smoothstep(0.26, 0.0, sweepAng) * (1.0 - r * 0.35);
                float leadBeam = smoothstep(0.018, 0.0, sweepAng) * (1.0 - r * 0.15);
                half3 radarCol = mix(half3(0.22h, 0.56h, 0.58h), half3(0.92h, 0.78h, 0.42h), half(sup * 0.35));
                col = mix(col, radarCol, half(clamp(wedge * 0.65 + leadBeam * 0.85, 0.0, 1.0)));
                alpha += (wedge * mix(0.10, 0.22, selected) + leadBeam * mix(0.18, 0.40, selected));
            }

            alpha = clamp(alpha * intensity, 0.0, 0.88);
            if (alpha < 0.008) discard_fragment();
            return float4(float3(col), alpha);
        }

        if (kind == 1) {
            // v42.0.7：按去程/返航分支只计算所需航线法向距离，并以平方距离跳过机影外 SDF。
            float s = in.uv.x;
            float h = in.uv.y;
            float L = in.arcMeta.x;
            float archR = in.arcMeta.y;
            float retR = archR * 0.46;
            float sc = max(0.05, in.arcMeta.z);
            float cyc = in.arcMeta.w;
            float sClamped = clamp(s, 0.0, 1.0);
            float lSc = L * sc;
            bool returning = (cyc >= 0.54);
            bool needOut = (!returning && cyc <= 0.52) || (in.extra.z > 0.5);

            float dOutPx = 1e6;
            if (needOut) {
                float yOut = archR * 4.0 * sClamped * (1.0 - sClamped);
                float slopeOut = archR * 4.0 * (1.0 - 2.0 * sClamped);
                dOutPx = (abs(s - sClamped) > 1e-4)
                    ? length(float2((s - sClamped) * L, (h - yOut) * L)) * sc
                    : abs(h - yOut) * lSc * rsqrt(1.0 + slopeOut * slopeOut);
            }
            float dRetPx = 1e6;
            if (returning) {
                float yRet = retR * 4.0 * sClamped * (1.0 - sClamped);
                float slopeRet = retR * 4.0 * (1.0 - 2.0 * sClamped);
                dRetPx = (abs(s - sClamped) > 1e-4)
                    ? length(float2((s - sClamped) * L, (h - yRet) * L)) * sc
                    : abs(h - yRet) * lSc * rsqrt(1.0 + slopeRet * slopeRet);
            }

            float4 outCol = float4(0.0);

            if (in.extra.z > 0.5 && s >= 0.02 && s <= 0.98) {
                float fadeEnds = smoothstep(0.02, 0.12, s) * (1.0 - smoothstep(0.88, 0.98, s));
                float lineOut = 1.0 - smoothstep(0.35, 0.95, dOutPx);
                float dashOut = smoothstep(0.04, 0.34, sin(s * lSc * 0.42 - tm * 2.0));
                outCol = lmOver(outCol, float3(0.96, 0.94, 0.88), lineOut * dashOut * fadeEnds * 0.28);
            }

            float tFly = returning
                ? (1.0 - clamp((cyc - 0.54) * (1.0 / 0.46), 0.0, 1.0))
                : clamp(cyc * 2.0, 0.0, 1.0);
            float curArchR = returning ? retR : archR;
            float yFly = curArchR * 4.0 * tFly * (1.0 - tFly);

            if (!returning && cyc <= 0.52) {
                float trailSpan = 0.26;
                if (s <= tFly && s >= max(0.0, tFly - trailSpan)) {
                    float trailT = 1.0 - (tFly - s) * (1.0 / 0.26);
                    float spreadPx = 0.95 + (1.0 - trailT) * 2.1;
                    float dtPx = (dOutPx - 0.85) / spreadPx;
                    float twin = exp(-dtPx * dtPx);
                    float core = (1.0 - smoothstep(0.28, spreadPx * 0.95, dOutPx));
                    float trailMask = max(core * 0.55, twin * 0.85) * pow(trailT, 1.85);
                    outCol = lmOver(outCol, float3(0.98, 0.97, 0.94), trailMask * 0.48);
                }
            } else if (returning) {
                float trailSpan = 0.16;
                if (s >= tFly && s <= min(1.0, tFly + trailSpan)) {
                    float trailT = 1.0 - (s - tFly) * (1.0 / 0.16);
                    float trailMask = (1.0 - smoothstep(0.32, 1.55, dRetPx)) * trailT * trailT;
                    outCol = lmOver(outCol, float3(0.95, 0.94, 0.91), trailMask * 0.26);
                }
            }

            float2 posFly = float2(tFly, yFly);
            float2 fwd2 = in.heading;
            float2 perp2 = float2(-fwd2.y, fwd2.x);
            float2 dpPx = (in.uv - posFly) * lSc;

            float planeRad = (in.params.y >= 1.5) ? 8.2 : 6.8;
            float flyFade = 0.85 + 0.15 * smoothstep(0.0, 0.05, tFly);

            float altPx = min(22.0, yFly * lSc);
            float2 shPx = (in.uv - float2(tFly, yFly - altPx / max(1.0, lSc))) * lSc;
            float shScale = max(0.68, 0.94 - altPx * 0.008);
            float2 qSh = float2(dot(shPx, fwd2), dot(shPx, perp2)) / (planeRad * shScale);
            int airEra = int(in.extra.y + 0.5);
            bool isBomber = (in.params.y >= 1.5);
            if (dot(qSh, qSh) < 1.8225) {
                float dSh = airPlaneSDF(qSh, airEra, isBomber);
                float shAlpha = (1.0 - smoothstep(-0.08, 0.20, dSh)) * max(0.11, 0.24 - altPx * 0.005) * flyFade;
                outCol = lmOver(outCol, float3(0.10, 0.08, 0.06), shAlpha);
            }

            float3 planeRGB = mix(in.color.rgb, float3(0.16, 0.22, 0.25), returning ? 0.36 : 0.22);
            float3 rimRGB = float3(0.97, 0.95, 0.90);
            int wingCount = isBomber ? 3 : 2;
            float invRadLead = 1.0 / planeRad;
            float invRadWing = 1.0 / (planeRad * 0.74);
            for (int m = 0; m < 3; m++) {
                if (m >= wingCount) break;
                float2 formOff = (m == 0)
                    ? float2(0.0, 0.0)
                    : ((m == 1) ? (fwd2 * (-9.4) + perp2 * 6.8) : (fwd2 * (-9.4) - perp2 * 6.8));
                float2 pLocal = dpPx - formOff;
                float2 qP = float2(dot(pLocal, fwd2), dot(pLocal, perp2)) * ((m == 0) ? invRadLead : invRadWing);
                if (dot(qP, qP) < 1.8225) {
                    float dP = airPlaneSDF(qP, airEra, isBomber);
                    float rimM = 1.0 - smoothstep(0.05, 0.19, dP);
                    float bodyM = 1.0 - smoothstep(-0.06, 0.05, dP);
                    float mAlpha = returning ? 0.78 : 0.96;
                    outCol = lmOver(outCol, rimRGB, rimM * 0.88 * mAlpha * flyFade);
                    outCol = lmOver(outCol, planeRGB, bodyM * mAlpha * flyFade);
                }
            }

            float finalA = clamp(outCol.a * intensity, 0.0, 0.94);
            if (finalA < 0.01) discard_fragment();
            return float4(outCol.rgb, finalA);
        }

        // kind == 2: 目标防空高炮黑烟团 + 间歇曳光/轰炸闪点
        float2 p = in.uv;
        if (dot(p, p) > 1.0) discard_fragment();
        float4 col = float4(0.0);
        for (int k = 0; k < 3; k++) {
            float fk = float(k);
            float cyc = fract(tm * 0.75 + phase * 0.27 + fk * 0.333);
            float ang = fk * 2.094 + phase;
            float2 ctr = float2(cos(ang), sin(ang)) * (0.28 + 0.24 * cyc);
            float2 dd = p - ctr;
            float d2 = dot(dd, dd);
            float flash = exp(-d2 * 42.0) * smoothstep(0.24, 0.0, cyc);
            float smoke = exp(-d2 * (18.0 - cyc * 9.0)) * smoothstep(0.06, 0.25, cyc) * (1.0 - cyc);
            col = lmOver(col, float3(0.20, 0.18, 0.16), smoke * 0.58);
            col = lmOver(col, float3(1.0, 0.78, 0.34), flash * 0.92);
        }
        float finalA = clamp(col.a * intensity, 0.0, 0.88);
        if (finalA < 0.01) discard_fragment();
        return float4(col.rgb, finalA);
    }
    """
}
