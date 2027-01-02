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

  // True physical-pixel size on high-DPI AMOLED screens
  float px = 1.0 / max(uSize.x * max(uDpr, 1.0), 1.0);

  float tilt = 0.42 + 0.03 * sin(uTime * 0.45);
  float rotAng = 0.15 * sin(uTime * 0.30) - 0.10;
  float cr = cos(rotAng);
  float sr = sin(rotAng);
  vec2 rq = mat2(cr, -sr, sr, cr) * q;
  rq.y /= max(tilt, 0.15);

  float r = length(rq);
  float a = r > 1e-6 ? atan(rq.y, rq.x) : 0.0;
  float R0 = 0.285 + 0.010 * sin(uTime * 0.55);
  float ringEnv = exp(-pow((r - R0) / 0.070, 2.0));

  // High-frequency 3-octave plasma filaments
  vec2 flow = vec2(cos(a - uTime * 0.48), sin(a - uTime * 0.48)) * 2.2;
  float n1 = fb(flow * 1.45 + vec2(r * 13.0 - uTime * 0.65, uTime * 0.30));
  float n2 = fb(flow * 3.10 + vec2(n1 * 2.4, -uTime * 0.52));
  float n3 = fb(flow * 5.20 - vec2(uTime * 0.25, r * 18.0));

  float ridge1 = pow(max(1.0 - abs(2.0 * n2 - 1.0), 0.0001), 4.2);
  float ridge2 = pow(max(1.0 - abs(2.0 * n3 - 1.0), 0.0001), 5.0);
  float helix = 0.5 + 0.5 * sin(a * 4.0 - r * 28.0 + uTime * 1.9 + n1 * 3.4);
  float caustic = pow(max(helix, 0.0001), 5.5);

  // Razor-sharp physical-pixel orbital filaments
  float photonW = max(px * 2.4, 0.0014);
  float rimW = max(px * 1.9, 0.0011);
  float outerW = max(px * 1.7, 0.0010);
  float photon = exp(-pow(abs(r - R0 * 0.76) / photonW, 2.0)) * 1.15;
  float rim = exp(-pow(abs(r - R0 * 1.00) / rimW, 2.0)) * 0.92;
  float outer = exp(-pow(abs(r - R0 * 1.14) / outerW, 2.0)) * (0.28 + 0.72 * ridge1);
  float aura = exp(-pow(abs(r - R0) / 0.145, 1.45)) * 0.22;

  float dop = 0.70 + 0.45 * sin(a + 0.55 + uTime * 0.30);
  float filaments = ringEnv * (0.16 + 0.48 * n1 + 0.92 * ridge1 + 0.58 * ridge2 + 0.52 * caustic);
  float energy = (filaments + photon + rim + outer) * dop + aura;

  // Deep obsidian core occlusion
  float core = smoothstep(R0 * 0.60, R0 * 0.77, r);
  energy *= mix(0.08, 1.0, core);

  // 16 crisp pinpoint orbiting sparks
  float sparks = 0.0;
  float sparkCoreW = max(px * 2.0, 0.0012);
  for (int i = 0; i < 16; i++) {
    float fi = float(i);
    float sp = uTime * (0.44 + 0.06 * mod(fi, 5.0)) + fi * 1.73;
    float sr_ = R0 * (0.80 + 0.42 * h2(vec2(fi, 3.1)));
    vec2 spPos = vec2(cos(sp) * sr_, sin(sp) * sr_ * tilt);
    spPos = mat2(cr, sr, -sr, cr) * spPos;
    float d = length(q - spPos);
    float tw = 0.40 + 0.60 * sin(uTime * 2.9 + fi * 5.1);
    float coreDot = exp(-pow(d / sparkCoreW, 2.0)) * 1.3;
    float haloDot = exp(-pow(d / (sparkCoreW * 3.8), 2.0)) * 0.18;
    sparks += (coreDot + haloDot) * tw;
  }

  energy *= verticalMask;
  sparks *= verticalMask;

  // Controlled ACES ramp so internal filament striations stay crisp (zero flat white blob)
  vec3 darkC = vec3(0.24, 0.012, 0.05) * energy;
  darkC += vec3(1.0, 0.18, 0.36) * pow(max(energy, 0.0001), 1.18) * 0.78;
  darkC += vec3(1.0, 0.56, 0.44) * smoothstep(0.45, 1.45, energy) * 0.68;
  darkC += vec3(1.0, 0.94, 0.90) * smoothstep(1.25, 2.35, energy) * 0.78;
  darkC += vec3(1.0, 0.88, 0.82) * sparks * 0.88;
  darkC = max(darkC, 0.0);
  darkC = (darkC * (2.51 * darkC + 0.03)) / (darkC * (2.43 * darkC + 0.59) + 0.14);

  // Crisp jewel-toned ink on gallery alabaster (#F7F7F9)
  vec3 alabaster = vec3(0.968, 0.968, 0.976);
  vec3 lightC = alabaster;
  lightC = mix(lightC, vec3(1.0, 0.66, 0.73), smoothstep(0.05, 0.48, energy) * 0.62);
  lightC = mix(lightC, vec3(0.94, 0.13, 0.32), smoothstep(0.28, 1.05, energy) * 0.88);
  lightC = mix(lightC, vec3(0.48, 0.02, 0.15), smoothstep(0.95, 1.85, energy) * 0.65);
  lightC = mix(lightC, vec3(0.92, 0.14, 0.34), clamp(sparks * 0.85, 0.0, 1.0));

  vec3 finalC = mix(darkC, lightC, clamp(uLightMode, 0.0, 1.0));
  float dither = (h2(uv + 0.37) - 0.5) / 255.0;
  fragColor = vec4(clamp(finalC + dither, 0.0, 1.0), 1.0);
}
