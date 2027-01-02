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
  for (int i = 0; i < 4; i++) {
    s += a * ns(p);
    p = rot * p * 2.02 + 5.7;
    a *= 0.5;
  }
  return s;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uvNorm = frag / max(uSize, vec2(1.0));
  vec2 p = (frag - 0.5 * uSize) / max(uSize.x, 1.0);
  p.y = -p.y;
  float aspect = uSize.y / max(uSize.x, 1.0);

  // Seamless serene horizon dome centered in the upper stage.
  vec2 q = p - vec2(0.0, aspect * 0.12);
  float breath = 1.0 + 0.045 * sin(uTime * 0.55);

  // Gentle curved horizon crest (wide parabola, zero crossing wires).
  float archY = -0.055 + 0.44 * q.x * q.x * (0.94 + 0.06 * cos(uTime * 0.4));
  float d = q.y - archY;

  float viewportMask =
      smoothstep(0.0, 0.12, uvNorm.x) *
      (1.0 - smoothstep(0.88, 1.0, uvNorm.x)) *
      smoothstep(0.0, 0.10, uvNorm.y) *
      (1.0 - smoothstep(0.42, 0.68, uvNorm.y));
  if (viewportMask <= 0.0001) {
    vec3 bg = mix(vec3(0.0), vec3(0.9686, 0.9686, 0.9765), clamp(uLightMode, 0.0, 1.0));
    fragColor = vec4(bg, 1.0);
    return;
  }

  // Low-frequency atmospheric mist warp for organic aurora drift.
  float drift = fb(vec2(q.x * 2.2 + uTime * 0.08, q.y * 1.9 - uTime * 0.05));
  float mistDrift = fb(vec2(q.x * 1.5 - uTime * 0.06, q.y * 2.6 + 3.1));

  // Smooth oval & vertical edge fades so no rectangular clipping ever appears.
  float edgeX = 1.0 - smoothstep(0.16, 0.56, abs(q.x));
  float topFade = 1.0 - smoothstep(0.14, 0.52, q.y);
  float bottomFade = smoothstep(-0.32, -0.02, q.y);
  float stageMask = edgeX * topFade * bottomFade * viewportMask;

  // Upward dawn aurora bloom resting cleanly along the horizon dome.
  float aboveDist = max(d, 0.0);
  float halo = exp(-aboveDist * 7.8 / breath) * exp(-q.x * q.x * 4.2);
  float wideGlow = exp(-(q.x * q.x * 2.6 + (d - 0.04) * (d - 0.04) * 14.0));
  float aurora = (halo * (0.72 + 0.38 * drift) + wideGlow * 0.42 * (0.65 + 0.45 * mistDrift));

  // Crisp single hairline horizon crest with soft optical falloff.
  float px = 1.0 / max(uSize.x * max(uDpr, 1.0), 1.0);
  float lineW = max(px * 2.2, 0.0014);
  float crest = exp(-abs(d) / lineW) * edgeX;
  float crestSoft = exp(-abs(d) / (lineW * 5.2)) * edgeX;

  // Subtle dissolving reflection mist just below the crest.
  float belowGlow = smoothstep(-0.18, 0.0, d) * (1.0 - smoothstep(-0.01, 0.015, d));
  belowGlow *= exp(-q.x * q.x * 5.0) * (0.45 + 0.55 * mistDrift);

  // Palette: Sique Sapphire (#0A84FF) -> Glacier Cyan (#22D3EE) -> Pearl mist.
  vec3 sapphire = vec3(0.039, 0.518, 1.0);
  vec3 cyan = vec3(0.133, 0.827, 0.933);
  vec3 pearl = vec3(0.88, 0.96, 1.0);

  vec3 auroraTint = mix(sapphire, cyan, smoothstep(-0.26, 0.26, q.x) * 0.55 + drift * 0.35);

  // Dark canvas: luminous OLED horizon.
  vec3 darkC = vec3(0.0);
  darkC += auroraTint * aurora * 0.72;
  darkC += mix(sapphire, cyan, 0.45) * belowGlow * 0.34;
  darkC += mix(sapphire, pearl, 0.55) * crestSoft * 0.34;
  darkC += pearl * crest * 0.88;
  darkC *= viewportMask * smoothstep(-0.30, 0.02, q.y) * (1.0 - smoothstep(0.16, 0.54, q.y));
  darkC = max(darkC, 0.0);
  darkC = (darkC * (2.51 * darkC + 0.03)) / (darkC * (2.43 * darkC + 0.59) + 0.14);

  // Light canvas: calm alabaster dawn wash.
  vec3 alabaster = vec3(0.9686, 0.9686, 0.9765);
  float lightInk = clamp((aurora * 0.42 + belowGlow * 0.18 + crestSoft * 0.24) * stageMask, 0.0, 1.0);
  vec3 lightC = alabaster;
  lightC = mix(lightC, vec3(0.56, 0.84, 0.99), smoothstep(0.03, 0.45, lightInk) * 0.58);
  lightC = mix(lightC, vec3(0.04, 0.48, 0.96), smoothstep(0.28, 0.85, lightInk) * 0.62);
  lightC = mix(lightC, vec3(0.05, 0.46, 0.95), clamp(crest * viewportMask * 0.72, 0.0, 1.0));

  vec3 finalC = mix(darkC, lightC, clamp(uLightMode, 0.0, 1.0));
  float dither = (h2(frag + 0.37) - 0.5) / 255.0;
  fragColor = vec4(clamp(finalC + dither, 0.0, 1.0), 1.0);
}
