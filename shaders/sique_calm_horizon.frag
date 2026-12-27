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
  for (int i = 0; i < 5; i++) {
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
  vec2 q = p - vec2(0.0, aspect * 0.145);

  float px = 1.0 / max(uSize.x * max(uDpr, 1.0), 1.0);
  float crestW = max(px * 2.0, 0.0012);

  float rad = length(q * vec2(0.85, 1.25));
  float nebula = exp(-rad * rad * 5.2) * (0.35 + 0.65 * fb(q * 3.0 + vec2(uTime * 0.12, -uTime * 0.08)));

  vec3 darkC = vec3(0.03, 0.16, 0.48) * nebula * 0.46;
  float inkField = nebula * 0.30;

  // 5 layered silk wave ribbons with razor-sharp crystalline crest lines
  for (int i = 0; i < 5; i++) {
    float fi = float(i);
    float phase = uTime * (0.48 + 0.09 * fi) + fi * 1.28;
    float amp = 0.078 + 0.015 * fi;
    float freq = 2.6 + fi * 0.58;
    float warp = (fb(vec2(q.x * 2.6 + uTime * 0.15, fi * 3.7)) - 0.5) * 0.105;
    float yOff = (fi - 2.0) * 0.052 + sin(q.x * freq + phase) * amp + warp;
    float dy = q.y - yOff;

    float crest = exp(-pow(abs(dy) / crestW, 1.75)) * 1.15;
    float subCrest = exp(-pow(abs(dy) / (crestW * 3.6), 1.5)) * 0.24;
    float silk = smoothstep(0.008, -0.15, dy) * exp(clamp(dy * 9.5, -14.0, 0.0)) * 0.16;
    float xMask = smoothstep(0.56, 0.18, abs(q.x));
    float trav = 0.58 + 0.58 * sin(q.x * 4.5 - uTime * 1.60 + fi * 2.0);

    float e = (crest * trav + subCrest + silk) * xMask;
    vec3 tint = mix(vec3(0.05, 0.40, 1.0), vec3(0.14, 0.88, 0.99), fi / 4.0);
    darkC += tint * e;
    darkC += vec3(0.90, 0.98, 1.0) * pow(max(crest * trav * xMask, 0.0001), 1.45) * 0.68;
    inkField += e * 0.52;
  }

  // 16 pinpoint rising micro-motes
  float motes = 0.0;
  float moteW = max(px * 1.9, 0.0011);
  for (int i = 0; i < 16; i++) {
    float fi = float(i);
    float life = fract(uTime * (0.15 + 0.05 * h2(vec2(fi, 1.9))) + fi * 0.37);
    float x = (h2(vec2(fi, 7.1)) - 0.5) * 0.80 + 0.035 * sin(uTime * 1.05 + fi * 2.4);
    float y = -0.14 + life * 0.56;
    float d = length(q - vec2(x, y));
    float fade = smoothstep(0.0, 0.18, life) * (1.0 - smoothstep(0.72, 1.0, life));
    motes += (exp(-pow(d / moteW, 2.0)) * 1.25 + exp(-pow(d / (moteW * 3.6), 2.0)) * 0.14) * fade;
  }
  darkC += vec3(0.62, 0.92, 1.0) * motes * 0.88;

  float verticalMask = smoothstep(-aspect * 0.10, aspect * 0.06, p.y);
  darkC *= verticalMask;
  inkField *= verticalMask;
  motes *= verticalMask;

  darkC = max(darkC, 0.0);
  darkC = (darkC * (2.51 * darkC + 0.03)) / (darkC * (2.43 * darkC + 0.59) + 0.14);

  vec3 alabaster = vec3(0.968, 0.968, 0.976);
  vec3 lightC = alabaster;
  lightC = mix(lightC, vec3(0.54, 0.82, 0.98), smoothstep(0.05, 0.55, inkField) * 0.62);
  lightC = mix(lightC, vec3(0.03, 0.42, 0.90), smoothstep(0.28, 1.08, inkField) * 0.88);
  lightC = mix(lightC, vec3(0.01, 0.20, 0.54), smoothstep(0.95, 1.85, inkField) * 0.58);
  lightC = mix(lightC, vec3(0.04, 0.48, 0.95), clamp(motes * 0.85, 0.0, 1.0));

  vec3 finalC = mix(darkC, lightC, clamp(uLightMode, 0.0, 1.0));
  float dither = (h2(uv + 0.37) - 0.5) / 255.0;
  fragColor = vec4(clamp(finalC + dither, 0.0, 1.0), 1.0);
}
