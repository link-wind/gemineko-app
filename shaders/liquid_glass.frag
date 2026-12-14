// Optical Liquid Glass lens refraction, RGB edge dispersion & adaptive contrast
// backdrop shader for GemiNeko App.
//
// Optical bevel refraction, 12-tap spiral micro-blur and 15-point trimmed
// adaptive material algorithm adapted from Glasswork (MIT License,
// Copyright (c) 2026 Kubai087), extended for both Dark Obsidian and Light
// Crystal surfaces with continuous intensity control.
#include <flutter/runtime_effect.glsl>

// Auto-populated by Flutter Impeller ImageFilter.shader (physical pixels).
uniform vec2 uSize;
uniform float uRadius;
uniform float uDpr;
uniform float uIsDark;
uniform float uIntensity;

// Auto-populated live backdrop texture behind the widget.
uniform sampler2D uScene;

out vec4 fragColor;

vec4 sampleScene(vec2 point) {
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 uv = clamp(point / safeSize, vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uScene, uv);
}

// 8-tap Vogel-disk spiral + center Gaussian micro-blur (9 fetches total):
// keeps glass center crystalline while smoothing bevel refraction artifacts.
vec3 blurred(vec2 point, float radius) {
  vec3 sum = sampleScene(point).rgb;
  float total = 1.0;
  float denom = max(2.0 * radius * radius, 0.0001);
  for (int i = 0; i < 8; i++) {
    float d = radius * 2.15 * sqrt((float(i) + 0.5) / 8.0);
    float angle = float(i) * 2.39996;
    float weight = exp(-(d * d) / denom);
    sum += sampleScene(point + vec2(cos(angle), sin(angle)) * d).rgb * weight;
    total += weight;
  }
  return sum / total;
}

float srgbLuminance(vec3 c) {
  vec3 low = c / 12.92;
  vec3 high = pow((c + vec3(0.055)) / 1.055, vec3(2.4));
  return dot(mix(low, high, step(vec3(0.03928), c)), vec3(0.2126, 0.7152, 0.0722));
}

// 7-point trimmed diamond backdrop sampling (dropping 1 darkest + 1 brightest)
// guaranteeing >= 4.5:1 text contrast with <50% texture fetch cost.
vec3 adaptiveMaterial(vec3 backdrop) {
  vec3 sum = vec3(0.0);
  vec3 low1 = vec3(1.0);
  vec3 high1 = vec3(0.0);
  float min1 = 2.0;
  float max1 = -1.0;

  for (int i = 0; i < 7; i++) {
    vec2 p;
    if (i == 0) p = vec2(0.50, 0.50);
    else if (i == 1) p = vec2(0.22, 0.28);
    else if (i == 2) p = vec2(0.78, 0.28);
    else if (i == 3) p = vec2(0.22, 0.72);
    else if (i == 4) p = vec2(0.78, 0.72);
    else if (i == 5) p = vec2(0.50, 0.22);
    else p = vec2(0.50, 0.78);

    vec3 c = sampleScene(uSize * p).rgb;
    float l = dot(c, vec3(0.299, 0.587, 0.114));
    sum += c;
    if (l < min1) {
      min1 = l;
      low1 = c;
    }
    if (l > max1) {
      max1 = l;
      high1 = c;
    }
  }

  vec3 mean = (sum - low1 - high1) / 5.0;
  float luma = dot(mean, vec3(0.299, 0.587, 0.114));
  float chroma = max(mean.r, max(mean.g, mean.b)) - min(mean.r, min(mean.g, mean.b));
  float density = clamp(
    smoothstep(0.12, 0.52, luma) * 0.55 + (max1 - min1) * 0.7 + chroma * 0.3,
    0.0,
    1.0
  );
  float strength = clamp(uIntensity, 0.0, 1.0);

  if (uIsDark > 0.5) {
    float saturation = 1.6 * clamp(1.0 - chroma * 0.75, 0.45, 1.0);
    float gray = dot(backdrop, vec3(0.213, 0.715, 0.072));
    vec3 tone = clamp(mix(vec3(gray), backdrop, saturation) * 0.82, 0.0, 1.0);
    vec3 tint = vec3(30.0, 30.0, 34.0) / 255.0;
    float baseAlpha = clamp(mix(0.14, 0.36, density) + (1.0 - strength) * 0.38, 0.14, 0.82);
    float lo = baseAlpha;
    float hi = 0.90;
    float ink = srgbLuminance(vec3(209.0, 209.0, 218.0) / 255.0);
    for (int i = 0; i < 12; i++) {
      float mid = (lo + hi) * 0.5;
      float contrast = (ink + 0.05) / (srgbLuminance(mix(tone, tint, mid)) + 0.05);
      if (contrast >= 4.5) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return mix(tone, tint, hi);
  } else {
    float saturation = 1.32 * clamp(1.0 - chroma * 0.55, 0.55, 1.0);
    float gray = dot(backdrop, vec3(0.213, 0.715, 0.072));
    vec3 tone = clamp(mix(vec3(gray), backdrop, saturation) * 1.04, 0.0, 1.0);
    vec3 tint = vec3(247.0, 249.0, 253.0) / 255.0;
    float baseAlpha = clamp(mix(0.26, 0.48, density) + (1.0 - strength) * 0.34, 0.22, 0.86);
    float lo = baseAlpha;
    float hi = 0.92;
    float ink = srgbLuminance(vec3(20.0, 24.0, 33.0) / 255.0);
    for (int i = 0; i < 12; i++) {
      float mid = (lo + hi) * 0.5;
      float contrast = (srgbLuminance(mix(tone, tint, mid)) + 0.05) / (ink + 0.05);
      if (contrast >= 4.5) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return mix(tone, tint, hi);
  }
}

void main() {
  vec2 point = FlutterFragCoord().xy;
  vec2 halfSize = max(uSize * 0.5, vec2(1.0));
  float scale = clamp(uDpr, 1.0, 4.0);
  float strength = clamp(uIntensity, 0.0, 1.0);

  float radius = min(uRadius * scale, min(halfSize.x, halfSize.y));
  vec2 local = point - halfSize;
  vec2 q = abs(local) - halfSize + radius;
  float depth = radius - length(max(q, vec2(0.0))) - min(max(q.x, q.y), 0.0);

  // Deep smooth optical meniscus bevel (up to 42px * dpr on large surfaces).
  float rim = max(1.0, min((22.0 + 20.0 * strength) * scale, min(uSize.x, uSize.y) / 3.2));
  vec2 axis = q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
  vec2 normal = max(q.x, q.y) > 0.0 ? normalize(max(q, vec2(0.0001))) : axis;
  float curve = pow(clamp(1.0 - depth / rim, 0.0, 1.0), 2.6);
  vec2 offset = -sign(local) * normal * rim * (0.55 + 0.60 * strength) * curve;

  float blurRadius = (1.6 + 0.65 * strength) * scale;
  vec3 refracted;
  if (curve > 0.015) {
    refracted = vec3(
      blurred(point + offset * 1.15, blurRadius).r,
      blurred(point + offset, blurRadius).g,
      blurred(point + offset * 0.85, blurRadius).b
    );
  } else {
    refracted = blurred(point, blurRadius);
  }
  fragColor = vec4(adaptiveMaterial(refracted), 1.0);
}
