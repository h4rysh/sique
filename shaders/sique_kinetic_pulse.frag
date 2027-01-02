#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uLightMode;
uniform float uDpr;

out vec4 fragColor;

float h2(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float ns(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  return mix(
    mix(h2(i), h2(i + vec2(1.0, 0.0)), f.x),
    mix(h2(i + vec2(0.0, 1.0)), h2(i + vec2(1.0, 1.0)), f.x),
    f.y
  );
}

float fb(vec2 p) {
  float a = 0.5;
  float s = 0.0;
  mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
  for (int i = 0; i < 3; i++) {
    s += a * ns(p);
    p = rot * p * 2.03 + 7.1;
    a *= 0.5;
  }
  return s;
}

void main() {
  vec2 uv = FlutterFragCoord().xy;
  vec2 p = (uv - 0.5 * uSize) / max(uSize.x, 1.0);
  p.y = -p.y;
  float aspect = uSize.y / max(uSize.x, 1.0);
  float verticalMask = smoothstep(-aspect * 0.10, aspect * 0.06, p.y);
  if (verticalMask <= 0.0001) {
    vec3 bg = mix(vec3(0.0), vec3(0.968, 0.968, 0.976), clamp(uLightMode, 0.0, 1.0));
    fragColor = vec4(bg, 1.0);
    return;
  }
  vec2 q = p - vec2(0.0, aspect * 0.145);

  float px = 1.0 / max(uSize.x * max(uDpr, 1.0), 1.0);
  float ringW = max(px * 1.85, 0.0011);

  float tilt = 0.58 + 0.035 * sin(uTime * 0.4);
  vec2 rq = vec2(q.x, q.y / tilt);
  float r = length(rq);
  float a = r > 1e-6 ? atan(rq.y, rq.x) : 0.0;

  float centerGlow = exp(-r * r * 11.0) * (0.50 + 0.50 * fb(q * 3.8 + uTime * 0.22));
  vec3 darkC = vec3(0.02, 0.50, 0.34) * centerGlow * 0.58;
  float inkField = centerGlow * 0.42;

  // Hoist continuous periodic noise outside the 6-ring loop (removes ±π seam).
  float ringNoise = fb(vec2(cos(a), sin(a)) * 1.5 + vec2(r * 16.0 - uTime * 0.8, 0.0));

  // 6 razor-sharp concentric optical rings with traveling comet arcs
  for (int i = 0; i < 6; i++) {
    float fi = float(i);
    float cycle = fract(uTime * 0.24 + fi / 6.0);
    float rr = mix(0.045, 0.46, cycle);
    float w = ringW * (1.0 + 0.45 * cycle);
    float ring = exp(-pow(abs(r - rr) / w, 1.75));
    float soft = exp(-pow(abs(r - rr) / (w * 5.2), 1.35)) * 0.16;
    float fade = smoothstep(0.0, 0.12, cycle) * (1.0 - smoothstep(0.76, 1.0, cycle));

    float dir = mod(fi, 2.0) < 0.5 ? 1.0 : -1.0;
    float head = uTime * dir * (1.12 + 0.16 * fi) + fi * 1.75;
    float da = mod(a - head + 3.1416, 6.2832) - 3.1416;
    float comet = da < 0.0 ? exp(clamp(da * 2.1, -12.0, 0.0)) : exp(clamp(-da * 16.0, -12.0, 0.0));

    float e = (ring * (0.28 + 1.25 * comet + 0.26 * ringNoise) + soft * (0.35 + comet)) * fade;
    vec3 tint = mix(vec3(0.08, 0.78, 0.46), vec3(0.22, 0.96, 0.78), fi / 5.0);
    darkC += tint * e * 0.98;
    darkC += vec3(0.90, 1.0, 0.96) * pow(max(ring * comet * fade, 0.0001), 1.4) * 0.76;
    inkField += e * 0.68;
  }

  float coreDotW = max(px * 5.0, 0.008);
  float core = exp(-pow(r / coreDotW, 2.0)) * 1.15 + exp(-pow(r / 0.055, 2.0)) * 0.22;
  darkC += vec3(0.55, 1.0, 0.84) * core;
  inkField += core * 0.48;

  // 16 pinpoint orbital stars
  float sparks = 0.0;
  float spW = max(px * 1.9, 0.0011);
  for (int i = 0; i < 16; i++) {
    float fi = float(i);
    float ang = uTime * (0.38 + 0.08 * mod(fi, 4.0)) + fi * 2.39;
    float rr = 0.12 + 0.30 * h2(vec2(fi, 4.3));
    vec2 sp = vec2(cos(ang) * rr, sin(ang) * rr * tilt);
    float d = length(q - sp);
    float tw = 0.40 + 0.60 * sin(uTime * 3.2 + fi * 3.9);
    sparks += (exp(-pow(d / spW, 2.0)) * 1.25 + exp(-pow(d / (spW * 3.5), 2.0)) * 0.15) * tw;
  }
  darkC += vec3(0.78, 1.0, 0.92) * sparks * 0.90;

  darkC *= verticalMask;
  inkField *= verticalMask;
  sparks *= verticalMask;

  darkC = max(darkC, 0.0);
  darkC = (darkC * (2.51 * darkC + 0.03)) / (darkC * (2.43 * darkC + 0.59) + 0.14);

  vec3 alabaster = vec3(0.968, 0.968, 0.976);
  vec3 lightC = alabaster;
  lightC = mix(lightC, vec3(0.54, 0.92, 0.78), smoothstep(0.05, 0.52, inkField) * 0.62);
  lightC = mix(lightC, vec3(0.04, 0.60, 0.40), smoothstep(0.28, 1.08, inkField) * 0.88);
  lightC = mix(lightC, vec3(0.01, 0.30, 0.20), smoothstep(0.95, 1.85, inkField) * 0.58);
  lightC = mix(lightC, vec3(0.04, 0.68, 0.44), clamp(sparks * 0.85, 0.0, 1.0));

  vec3 finalC = mix(darkC, lightC, clamp(uLightMode, 0.0, 1.0));
  float dither = (h2(uv + 0.37) - 0.5) / 255.0;
  fragColor = vec4(clamp(finalC + dither, 0.0, 1.0), 1.0);
}
