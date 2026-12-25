/// Positions of values in the uniform block. The names are handed to the shader as `S_name`, so the two sides cannot drift apart.
enum Slot: Int, CaseIterable {
    /// Ground point in pixels, units per pixel.
    case view = 0
    /// Eyes open, mouth open, happy, dizzy.
    case face
    /// Outline width, shadow strength, loading spinner position or -1, ball.
    case style
    case up
    /// Direction towards the light that casts the shadow.
    case light
    case spine = 5
    case legs = 8
    case ears = 24
    case tail = 28
    case tailBound = 41
    case head, headX, headY, headZ, bodyX, bodyY, bodyZ
    /// Spheres around the torso with its legs, and around the whole cat.
    case bodyBound, bound
    case skull, jaw, jawAt, earShape, headBlend, bodyBlend
    /// Colors, each with one more number: pattern, eye radius, whether eyes are filled, number of patches, eyes to the side, eyes up, mouth down.
    case fur, marks, folds, border, eyeRing, eyeInside, eyeLines
    /// Three for each patch: where and on which part, how large, which color.
    case patches = 64
    case count = 100
}

enum ShaderSource {
    /// The full source. Tools can pass a different `body` to try changes without rebuilding.
    static func text(body: String? = nil) -> String {
        let slots = Slot.allCases.map { "#define S_\($0) \($0.rawValue)" }
        return (["#include <metal_stdlib>", "using namespace metal;"] + slots).joined(separator: "\n") + (body ?? standard)
    }

    static let standard = #"""

    struct Raster { float4 position [[position]]; };

    vertex Raster cat_vertex(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        return { float4(p * 2.0 - 1.0, 0.0, 1.0) };
    }

    // MARK: Shape: a distance field built from the bones

    static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * 0.25; }

    static float cone(float3 p, float4 a, float4 b) {
        float3 pa = p - a.xyz, ba = b.xyz - a.xyz;
        float h = clamp(dot(pa, ba) / (dot(ba, ba) + 1e-6), 0.0, 1.0);
        return length(pa - ba * h) - mix(a.w, b.w, h);
    }

    // Ears are cones that are thinner from front to back than from side to side, ending in a ball that the sides run into smoothly. Everything is in the head's own frame.
    static float ear(float3 h, float4 a, float4 b, float4 shape) {
        float3 ba = b.xyz - a.xyz, z = normalize(ba), x = normalize(float3(1.0, 0.0, 0.0) - z * z.x), pa = h - a.xyz;
        float len = length(ba), t = dot(pa, z) / len, r = mix(a.w, b.w, pow(clamp(t, 0.0, 1.0), shape.z));
        float k = clamp(shape.z * (a.w - b.w) / len, 0.0, 0.9);  // how fast the sides close in at the tip
        float3 q = pa - z * (t > 1.0 ? len - b.w * k : clamp(t, 0.0, 1.0) * len);
        if (t > 1.0) r = b.w * sqrt(1.0 + k * k);
        float side = length(q - x * dot(q, x));
        return (length(float2(side, dot(q, x) * mix(1.0, shape.w, smoothstep(0.0, 0.45, t)))) - r) * 0.80;
    }

    static float ellipsoid(float3 p, float3 r) {
        float a = length(p / r), b = length(p / (r * r));
        return a * (a - 1.0) / max(b, 1e-4);
    }

    static float3 toHead(float3 p, constant float4 *U) {
        float3 q = p - U[S_head].xyz;
        return float3(dot(q, U[S_headX].xyz), dot(q, U[S_headY].xyz), dot(q, U[S_headZ].xyz));
    }

    static float torso(float3 p, constant float4 *U) {
        return smin(cone(p, U[S_spine], U[S_spine + 1]), cone(p, U[S_spine + 1], U[S_spine + 2]), 0.10);
    }

    static float head(float3 h, constant float4 *U) {
        float d = ellipsoid(h, U[S_skull].xyz);
        d = smin(d, ellipsoid(h - U[S_jawAt].xyz, U[S_jaw].xyz), U[S_headBlend].x);
        float a = ear(h, U[S_ears], U[S_ears + 1], U[S_earShape]), b = ear(h, U[S_ears + 2], U[S_ears + 3], U[S_earShape]);
        return min(smin(d, a, U[S_headBlend].y), smin(d, b, U[S_headBlend].y));
    }

    static float leg(float3 p, constant float4 *L) {
        return min(smin(cone(p, L[0], L[1]), cone(p, L[1], L[2]), 0.06), cone(p, L[2], L[3]));
    }

    static float tail(float3 p, constant float4 *U) {
        float d = 1e3;
        for (int i = 0; i < 12; i++) d = min(d, cone(p, U[S_tail + i], U[S_tail + i + 1]));
        return d;
    }

    static float map(float3 p, constant float4 *U) {
        float b = torso(p, U), d = b;
        if (length(p - U[S_head].xyz) - 1.15 < b + 0.4) {
            float3 h = toHead(p, U);
            d = smin(b, head(h, U), mix(U[S_headBlend].w, U[S_headBlend].z, smoothstep(-0.28, 0.16, h.x - h.z * 0.42)));
        }
        for (int i = 0; i < 4; i += 2) d = smin(d, smin(b, smin(leg(p, U + S_legs + i * 4), leg(p, U + S_legs + i * 4 + 4), U[S_bodyBlend].y), U[S_bodyBlend].x), 0.03);
        if (length(p - U[S_tailBound].xyz) - U[S_tailBound].w < d + 0.22) d = min(d, smin(b, tail(p, U), U[S_bodyBlend].z));
        if (U[S_style].w > 0.5) return d;
        return -smin(-d, dot(p, U[S_up].xyz) - 0.004, 0.10);  // flattened where it meets the ground
    }

    // Distance to a few spheres around the cat: cheap, and never more than the true distance.
    static float bounds(float3 p, constant float4 *U) {
        float d = min(length(p - U[S_head].xyz) - 1.15, length(p - U[S_tailBound].xyz) - U[S_tailBound].w);
        return min(d, length(p - U[S_bodyBound].xyz) - U[S_bodyBound].w);
    }

    // MARK: Drawing

    static float inside(float d, float px) { return 1.0 - smoothstep(-px, px, d); }

    static float line(float2 p, float2 a, float2 b) {
        float2 pa = p - a, ba = b - a;
        return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
    }

    // Which part a point on the surface belongs to, and how far along that part it is. For soft edges also: how far it is from belonging to a leg, how far along that leg it is, and how far it is from belonging to the body.
    struct Place { int part; int limb; float along; float off; float shin; float neck; };
    constant int kHead = 0, kBody = 1, kLeg = 2, kTail = 3;  // as in Look.Patch.Part

    static Place place(float3 p, float3 h, constant float4 *U) {
        float dh = head(h, U), db = torso(p, U), dt = tail(p, U), dl = 9.0;
        int limb = 0;
        for (int i = 0; i < 4; i++) { float q = leg(p, U + S_legs + i * 4); if (q < dl) { dl = q; limb = i; } }
        float others = min(min(dh, db), dt), nearest = min(others, dl), off = max(dl - others, 0.03 - db), neck = db + 0.02 - dh;
        float3 a = U[S_legs + limb * 4 + 1].xyz, c = U[S_legs + limb * 4 + 2].xyz;
        float shin = dot(p - a, c - a) / dot(c - a, c - a);
        if (dt <= nearest + 0.004) {
            float best = 9.0, at = 0.0;
            for (int i = 0; i < 12; i++) {
                float3 pa = p - U[S_tail + i].xyz, ba = U[S_tail + i + 1].xyz - U[S_tail + i].xyz;
                float t = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0), q = length(pa - ba * t);
                if (q < best) { best = q; at = (float(i) + t) / 12.0; }
            }
            return { kTail, 0, at, off, shin, neck };
        }
        if (dl <= nearest + 0.004 && db > 0.03) return { kLeg, limb, shin, off, shin, neck };
        return { neck > 0.0 ? kHead : kBody, 0, 0.0, off, shin, neck };
    }

    // A point in the body's own frame.
    static float3 toBody(float3 p, constant float4 *U) {
        float3 b = p - U[S_spine + 1].xyz;
        return float3(dot(b, U[S_bodyX].xyz), dot(b, U[S_bodyY].xyz), dot(b, U[S_bodyZ].xyz));
    }

    static float3 tabby(Place at, float3 p, float3 h, float px, constant float4 *U) {
        float3 fur = U[S_fur].xyz, marks = U[S_marks].xyz;
        if (at.part == kTail) {  // rings, and a dark tip
            float s = abs(fract(at.along * 6.2 + 0.35) - 0.5);
            float3 c = mix(fur, marks, (1.0 - smoothstep(0.13 - px * 3.0, 0.13 + px * 3.0, s)) * step(0.12, at.along));
            return mix(c, marks, smoothstep(0.93 - px, 0.93 + px, at.along));
        }
        if (at.part == kLeg) {
            float3 a = U[S_legs + at.limb * 4 + 1].xyz, c = U[S_legs + at.limb * 4 + 2].xyz;
            float s = at.along;
            float side = dot(normalize(p - mix(a, c, clamp(s, 0.0, 1.0))), U[S_bodyY].xyz) * ((at.limb == 0 || at.limb == 2) ? 1.0 : -1.0);
            float w = 0.085 * smoothstep(-0.15, 0.55, side), q = min(abs(s - 0.42 + side * 0.08), abs(s - 0.86 + side * 0.08));
            return mix(fur, marks, (1.0 - smoothstep(w - px * 2.0, w + px * 2.0, q)) * step(0.01, w));
        }
        if (at.part == kHead) {
            float s = 9.0, sy = abs(h.y);
            if (h.x > 0.02) {  // three marks on the forehead
                float t = clamp((h.z - 0.21) / 0.23, 0.0, 1.0);
                for (int i = -1; i < 2; i++) { float k = float(i); s = min(s, line(h.yz, float2(k * 0.095, 0.23), float2(k * 0.135, 0.42 - abs(k) * 0.03)) - 0.027 * sin(t * 3.14) - 0.004); }
            }
            if (sy > 0.3) {  // two on each cheek
                float t = clamp((h.x + 0.06) / 0.24, 0.0, 1.0);
                s = min(s, line(h.xz, float2(0.15, -0.10), float2(-0.05, -0.07)) - 0.026 * sin(t * 3.14) - 0.002);
                s = min(s, line(h.xz, float2(0.12, -0.20), float2(-0.05, -0.19)) - 0.024 * sin(t * 3.14) - 0.002);
            }
            if (h.x < -0.06 && h.z < 0.42) s = min(s, (abs(fract(h.z * 4.4 + 0.2) - 0.5) - 0.17 * smoothstep(0.36, 0.05, sy)) * 0.22);  // back of the head
            return mix(fur, marks, 1.0 - smoothstep(-px, px, s));
        }
        float3 b = toBody(p, U);
        float along = b.x + 0.10 * b.z + 0.05 * sin(b.z * 7.0), w = 0.215 * smoothstep(-0.26, 0.40, b.z), q = abs(fract(along * 4.6 + 0.18) - 0.5);
        return mix(fur, marks, (1.0 - smoothstep(w - px * 6.0, w + px * 6.0, q)) * step(0.012, w));
    }

    // Areas in another color: eggs that are fixed to the head or the body, or everything from some point of a leg or the tail on. What is on the chest goes on where the legs begin.
    // The last number is 1 where one of them is.
    static float4 patched(float4 c, Place at, float3 p, float3 h, float px, constant float4 *U) {
        for (int i = 0; i < int(U[S_border].w); i++) {
            float4 where = U[S_patches + i * 3];
            int part = int(where.w);
            if (part != at.part && part != kLeg && (part != kBody || at.part == kTail)) continue;
            float d;
            if (part == kLeg) d = max((where.x - at.shin) * 0.3, at.off);
            else if (part == kTail) d = (where.x - at.along) * 0.3;
            else {
                float3 q = part == kHead ? h : toBody(p, U);
                d = ellipsoid(float3(q.x, abs(q.y), q.z) - where.xyz, U[S_patches + i * 3 + 1].xyz);
                if (part == kBody) d = max(d, at.neck);
            }
            c = mix(c, float4(U[S_patches + i * 3 + 2].xyz, 1.0), inside(d, px));
        }
        return c;
    }

    // Eyes, mouth and loading spinner, painted on the front of the head.
    static float3 face(float3 c, float3 h, float px, constant float4 *U) {
        float open = U[S_face].x, mouth = U[S_face].y;
        float R = U[S_marks].w, W = 0.0205 + max(0.0, px - 0.0125) * 0.35, k = R / 0.1155;  // the other eyes are drawn to go with ones of this radius
        float3 ink = U[S_eyeLines].xyz;
        float s = h.y >= 0.0 ? 1.0 : -1.0;
        float2 q = float2(abs(h.y) - U[S_eyeRing].w, h.z - U[S_eyeInside].w);
        float r = length(q);
        if (U[S_face].w > 0.5) {  // dizzy spirals
            float a = atan2(q.y, q.x) / 6.28318, d = abs(fract(r / 0.047 - a * s) - 0.5) * 0.047 - 0.0125;
            c = mix(c, ink, inside(d, px) * (1.0 - smoothstep(R + 0.012 - px, R + 0.012 + px, r)));
        } else if (U[S_face].z > 0.5) {  // smiling
            float2 e = q + float2(0.0, 0.045 * k);
            float a = atan2(e.x, e.y), d = abs(length(e) - 0.105 * k) - W * 1.25;
            c = mix(c, ink, inside(d, px) * (1.0 - smoothstep(-0.06, 0.06, abs(a) - 1.25)));
        } else if (open > 0.12) {
            float lid = mix(-R * 0.62, R + 0.05, open), d = max(r - R, q.y - lid);
            if (open <= 0.3) c = mix(c, ink, inside(abs(d) - W, px));
            else {
                if (U[S_folds].w > 0.5) c = mix(c, U[S_eyeInside].xyz, inside(d, px));
                c = mix(c, U[S_eyeRing].xyz, inside(abs(d) - W, px));
            }
        } else {  // closed
            float2 e = q - float2(0.0, 0.055 * k);
            float a = atan2(e.x, -e.y), d = abs(length(e) - 0.125 * k) - W * 1.05;
            c = mix(c, ink, inside(d, px) * (1.0 - smoothstep(-0.05, 0.05, abs(a) - 0.92)));
        }
        if (mouth > 0.05) {
            float2 m = float2(h.y, h.z + U[S_eyeLines].w + 0.03 * mouth);
            float hh = 0.165 * mouth + 0.015, hw = 0.155;
            float2 e = float2(m.x / (hw * (1.0 - 0.35 * clamp(-m.y / hh, 0.0, 1.0))), m.y / hh);
            float d = max(length(e) - 1.0, (m.y - hh * 0.55) / hh) * min(hh, hw), fy = hh * 0.55 - m.y;
            float3 k = mix(float3(0.66, 0.13, 0.22), float3(0.95, 0.52, 0.55), inside(length((m - float2(0.0, -hh * 0.72)) / float2(1.0, 0.75)) - 0.075, px));
            k = mix(k, float3(1.0), inside(abs(abs(m.x) - 0.078) - (0.032 - fy * 0.42), px) * step(0.0, fy) * step(fy, 0.075));  // fangs
            c = mix(c, k, inside(d, px));
        }
        if (U[S_style].z >= 0.0) {
            float2 m = float2(h.y, h.z - 0.285);
            for (int i = 0; i < 8; i++) {
                float a = float(i) * 0.785398;
                float2 k = float2(sin(a), cos(a));
                c = mix(c, float3(1.0), inside(line(m, k * 0.080, k * 0.128) - 0.019, px) * mix(0.18, 1.0, fract(float(i) / 8.0 - U[S_style].z)));
            }
        }
        return c;
    }

    // How much of the light reaching the ground point is blocked by a limb.
    static float blocked(float3 g, float3 l, float4 a, float4 b) {
        float3 u = b.xyz - a.xyz, w = g - a.xyz;
        float uu = dot(u, u) + 1e-6, ul = dot(u, l), uw = dot(u, w), lw = dot(l, w);
        float s = clamp((uw - ul * lw) / max(uu - ul * ul, 1e-5), 0.0, 1.0), t = max(ul * s - lw, 0.0);
        float d = length(w + l * t - u * s) - mix(a.w, b.w, s), soft = 0.05 + t * 0.30;
        return (1.0 - smoothstep(-soft * 0.9, soft * 1.35, d)) / (1.0 + t * 0.50);
    }

    static float groundShadow(float2 sp, constant float4 *U) {
        float3 up = U[S_up].xyz, g = float3(sp, -(sp.x * up.x + sp.y * up.y) / up.z), l = U[S_light].xyz;
        float s = max(blocked(g, l, U[S_spine], U[S_spine + 2]), blocked(g, l, float4(U[S_head].xyz, 0.47), float4(U[S_head].xyz + up * 0.1, 0.47)));
        for (int i = 0; i < 4; i++) s = max(s, blocked(g, l, U[S_legs + i * 4 + 1], U[S_legs + i * 4 + 3]));
        for (int i = 0; i < 12; i += 3) s = max(s, blocked(g, l, U[S_tail + i], U[S_tail + i + 3]));
        return s;
    }

    // Lines where one part passes in front of another. Like brush strokes, they are widest where the gap in depth is largest and taper to nothing where the parts join.
    static float stroke(float d, float gap, float px) {
        float w = 0.0105 * smoothstep(0.015, 0.22, gap);
        return clamp((w - abs(d)) / px + 0.5, 0.0, 1.0) * smoothstep(0.0, px * 0.8, w);
    }

    // The rim of the skull against the body behind it.
    static float headLine(float2 sp, float3 p, float px, constant float4 *U) {
        float3 r = U[S_skull].xyz, o = toHead(float3(sp, 0.0), U) / r, v = float3(U[S_headX].z, U[S_headY].z, U[S_headZ].z) / r;
        float t = -dot(o, v) / dot(v, v);
        float3 c = o + v * t;
        return stroke((length(c) - 1.0) * 0.5, t - p.z + 0.15, px) * (1.0 - smoothstep(0.30, 0.52, c.z)) * smoothstep(-0.95, -0.72, c.z);
    }

    // The edge of a leg against the body or the other legs.
    static float legLine(float2 sp, float3 p, float px, constant float4 *L) {
        float2 a = L[0].xy, b = L[1].xy, c = L[2].xy;
        float t = clamp(dot(sp - a, b - a) / (dot(b - a, b - a) + 1e-5), 0.0, 1.0), k = clamp(dot(sp - b, c - b) / (dot(c - b, c - b) + 1e-5), 0.0, 1.0);
        float e = length(sp - mix(a, b, t)) - mix(L[0].w, L[1].w, t), f = length(sp - mix(b, c, k)) - mix(L[1].w, L[2].w, k);
        float along = e < f ? t * 0.5 : 0.5 + k * 0.5, depth = e < f ? mix(L[0].z, L[1].z, t) : mix(L[1].z, L[2].z, k);
        return stroke(min(e, f), (depth - p.z + 0.10) * smoothstep(0.25, 0.65, along) * (1.0 - smoothstep(0.80, 1.0, along)), px);
    }

    // The edge of a tail that lies against the body.
    static float tailLine(float2 sp, float3 p, float px, constant float4 *U) {
        float best = 9.0, depth = 0.0, at = 0.0;
        for (int i = 3; i < 12; i++) {
            float2 a = U[S_tail + i].xy, b = U[S_tail + i + 1].xy;
            float t = clamp(dot(sp - a, b - a) / (dot(b - a, b - a) + 1e-5), 0.0, 1.0), d = length(sp - mix(a, b, t)) - mix(U[S_tail + i].w, U[S_tail + i + 1].w, t);
            if (d < best) { best = d; depth = mix(U[S_tail + i].z, U[S_tail + i + 1].z, t); at = (float(i) + t) / 12.0; }
        }
        return stroke(best, (depth - p.z + 0.18) * smoothstep(0.30, 0.55, at) * (1.0 - smoothstep(0.10, 0.30, torso(p, U))), px);
    }

    fragment float4 cat_fragment(Raster in [[stage_in]], constant float4 *U [[buffer(0)]]) {
        float px = U[S_view].z, ring = U[S_style].x;
        float2 sp = (in.position.xy - U[S_view].xy) * float2(px, -px);

        // March towards the cat, remembering how closely the ray passes anything on the way.
        float nearest = 1e3, passed = 1e3, last = 1e3, passedDepth = 0.0, lastDepth = 0.0;
        float2 off = sp - U[S_bound].xy;
        float reach = U[S_bound].w, away = length(off), margin = ring + 0.09;
        bool hit = false;
        float3 p = float3(sp, 0.0), closest = p;
        if (away < reach + margin) {
            float half_ = sqrt(max(reach * reach - away * away, 0.01)), end = U[S_bound].z - half_;
            p.z = U[S_bound].z + half_;
            for (int i = 0; i < 90; i++) {
                float far = bounds(p, U) - margin;
                if (far > 0.0) { p.z -= far + 0.02; last = 1e3; if (p.z < end) break; continue; }
                float d = map(p, U);
                if (d < nearest) { nearest = d; closest = p; }
                if (d > last && last < passed) { passed = last; passedDepth = lastDepth; }
                last = d; lastDepth = p.z;
                if (d < 0.0012) { hit = true; break; }
                p.z -= max(d * 0.93, 0.0015);
                if (p.z < end) break;
            }
        }

        // The steps may have missed the closest point by a little. In a large picture that would show as bumps where the outline ends.
        if (!hit && px < 0.009 && nearest > ring - px && nearest < ring + px + 0.006) {
            float h = 0.04;
            for (int i = 0; i < 4; i++, h *= 0.5) {
                float3 q = float3(sp, closest.z + h), r = float3(sp, closest.z - h);
                float a = map(q, U), b = map(r, U);
                if (a < nearest) { nearest = a; closest = q; }
                if (b < nearest) { nearest = b; closest = r; }
            }
        }

        float shadow = groundShadow(sp, U) * U[S_style].y;
        float outline = hit ? 1.0 : ring < 0.002 ? 0.0 : 1.0 - smoothstep(ring - px * 0.7, ring + px * 0.7, nearest);
        float4 result = float4(U[S_border].xyz * outline, outline);
        result.a += shadow * (1.0 - outline);
        float cover = hit ? 1.0 : 1.0 - smoothstep(0.0, px * 1.2, nearest);
        if (cover <= 0.0) return result;
        if (!hit) p = closest;  // the edge has the color of what it belongs to, not of what is behind

        float3 h = toHead(p, U), color = U[S_fur].xyz, folds = U[S_folds].xyz;
        if (U[S_fur].w > 0.5 || U[S_border].w > 0.5) {
            Place at = place(p, h, U);
            if (U[S_fur].w > 0.5) color = tabby(at, p, h, px, U);
            float4 c = patched(float4(color, 0.0), at, p, h, px, U);
            color = c.xyz;
            folds = mix(folds, color * 0.78 + 0.06, c.w);  // white paws have light gray folds, not those of the fur
        }
        if (h.x > 0.0 && head(h, U) <= min(torso(p, U), tail(p, U)) + 0.02) color = face(color, h, px, U);

        float gap = passedDepth - p.z, w = 0.0105 * smoothstep(0.16, 0.40, gap);
        float mark = clamp((w * 2.0 - passed) / px + 0.5, 0.0, 1.0) * smoothstep(0.0, px * 0.8, w);
        mark = max(mark, max(headLine(sp, p, px, U), tailLine(sp, p, px, U)));
        for (int i = 0; i < 4; i++) mark = max(mark, legLine(sp, p, px, U + S_legs + i * 4));
        color = mix(color, folds, mark * (1.0 - U[S_style].w));
        return mix(result, float4(color, 1.0), cover);
    }
    """#
}
