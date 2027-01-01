#version 460 core
#include <flutter/runtime_effect.glsl>

// A screen material (a 2-D material of the `screen` kind): the frame drawn
// into an image, painted back over the whole view through this — or, where
// layers can be filtered, filtering a layer the frame is drawn into (the
// first uniform and sampler are then set by the engine; see uMode). Effects
// are switches, applied in the order Material2DEffects lists them: the
// picture moved (pixelate, CRT bulge and fringes, chromatic aberration),
// bright things made to glow (bloom), its colour changed (grade, gradient
// map, greyscale), then lines, a vignette and grain over it. The layout is
// ScreenMaterialPass in lib/src/graphics/graphics_2d/materials/.

uniform vec2 uSize;            // the frame's width, height (px)
uniform vec4 uMode;            // seconds, filtering a layer (1), pixel ratio, unused
uniform vec4 uOn0;             // pixelate, crt, grade, gradient map
uniform vec4 uOn1;             // greyscale, scanlines, vignette, unused
uniform vec4 uPixel;           // pixel size, curvature, fringe (px), unused
uniform vec4 uGrade;           // brightness, contrast, saturation, hue (deg)
uniform vec4 uGradeTint;       // straight rgba
uniform vec4 uAmounts;         // gradient amount, greyscale, scanline amount, scanline spacing
uniform vec4 uVignette;        // amount, softness, gradient stops, unused
uniform vec4 uVignetteColour;  // straight rgba
uniform vec4 uStopColours[8];
uniform vec4 uStopAt[8];
uniform vec4 uOn2;             // chromatic aberration, bloom, grain, unused
uniform vec4 uBloom;           // strength, threshold, spread (px), aberration spread (px)
uniform vec4 uGrain;           // amount, size (px), unused, unused

uniform sampler2D uFrame;

out vec4 fragColor;

// Noise from a cell: 0 to 1, without sin (whose precision varies by GPU).
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * 0.1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

// What of the frame at [p] (logical px) glows: its colour, faded in as its
// brightest channel passes the threshold, so saturated colours glow too.
vec3 bright(vec2 p, vec2 size) {
  vec4 s = texture(uFrame, p / size);
  float m = max(s.r, max(s.g, s.b));
  return s.rgb * smoothstep(uBloom.y, uBloom.y + 0.4, m);
}

vec3 brightPair(vec2 p, vec2 d, vec2 size) {
  return bright(p + d, size) + bright(p - d, size);
}

vec3 hueShift(vec3 c, float a) {
  vec3 k = vec3(0.57735027);
  float cosA = cos(a);
  return c * cosA + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - cosA);
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  vec2 size = max(uSize, vec2(1.0));
  // A filtered layer is the right way up on every backend, OpenGL ES too
  // (Flutter 3.47, Windows: the y flip the ImageFilter.shader docs ask for
  // turned it upside down).
  // Filtering, the frame is in physical pixels: back to logical ones, which
  // the pixel sizes (pixelate, fringes, scanlines) are in.
  float ratio = uMode.z > 0.0 ? uMode.z : 1.0;
  fc /= ratio;
  size /= ratio;
  vec2 uv = fc / size;

  // Past the CRT's curved edge: black. Said at the end, not returned here:
  // an early return together with the gradient loop below crashed
  // Impeller's OpenGL ES shader compile (Windows) as the shader loaded.
  bool outside = false;
  if (uOn0.y > 0.5) {
    vec2 c = uv * 2.0 - 1.0;
    c *= 1.0 + uPixel.y * 0.25 * dot(c, c);
    uv = c * 0.5 + 0.5;
    outside = uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0;
  }
  vec2 p = uv * size;
  if (uOn0.x > 0.5) {
    float s = max(uPixel.x, 1.0);
    p = (floor(p / s) + 0.5) * s;
  }
  vec4 c = texture(uFrame, p / size);
  // Red and blue drawn apart: the CRT's fringe across, the lens's outwards
  // from the middle, more towards the corners.
  vec2 off = vec2(0.0);
  if (uOn0.y > 0.5) {
    off.x += uPixel.z * (uv.x - 0.5) * 2.0;
  }
  if (uOn2.x > 0.5) {
    vec2 d = (uv - 0.5) * 2.0;
    off += d * uBloom.w * (0.5 + 0.5 * dot(d, d));
  }
  if (dot(off, off) > 0.0) {
    c.r = texture(uFrame, (p + off) / size).r;
    c.b = texture(uFrame, (p - off) / size).b;
  }

  vec3 rgb = c.a > 0.0 ? c.rgb / c.a : c.rgb;
  vec3 weights = vec3(0.299, 0.587, 0.114);
  if (uOn2.y > 0.5) {
    // A spiral of taps out to the spread, turned from pixel to pixel so its
    // arms never show; the glow screened over the picture.
    vec2 cell = floor(fc);
    float turn = fract(52.9829189 * fract(0.06711056 * cell.x + 0.00583715 * cell.y)) * 6.2831853;
    vec2 x = vec2(cos(turn), sin(turn));
    vec2 y = vec2(-x.y, x.x);
    float k = max(uBloom.z, 1.0) / 24.0;
    vec3 light = brightPair(p, x * k * 1.5, size) * 0.150;
    light += brightPair(p, y * k * 3.0, size) * 0.125;
    light += brightPair(p, (x + y) * k * 3.6, size) * 0.105;
    light += brightPair(p, (x - y) * k * 5.0, size) * 0.090;
    light += brightPair(p, (x * 0.92 + y * 0.38) * k * 8.0, size) * 0.075;
    light += brightPair(p, (x * -0.38 + y * 0.92) * k * 10.0, size) * 0.062;
    light += brightPair(p, (x * 0.38 + y * 0.92) * k * 13.0, size) * 0.050;
    light += brightPair(p, (x * 0.92 - y * 0.38) * k * 16.0, size) * 0.040;
    light += brightPair(p, x * k * 20.0, size) * 0.030;
    light += brightPair(p, y * k * 24.0, size) * 0.024;
    light *= uBloom.x;
    // Over what was drawn: where the frame is clear, no glow shows.
    rgb = 1.0 - (1.0 - clamp(rgb, 0.0, 1.0)) * (1.0 - min(light, vec3(0.95)));
  }
  if (uOn0.z > 0.5) {
    rgb += uGrade.x;
    rgb = (rgb - 0.5) * uGrade.y + 0.5;
    rgb = mix(vec3(dot(rgb, weights)), rgb, uGrade.z);
    if (uGrade.w != 0.0) {
      rgb = hueShift(rgb, radians(uGrade.w));
    }
    rgb *= mix(vec3(1.0), uGradeTint.rgb, uGradeTint.a);
  }
  if (uOn0.w > 0.5) {
    float lum = clamp(dot(rgb, weights), 0.0, 1.0);
    vec3 g = uStopColours[0].rgb;
    for (int i = 1; i < 8; i++) {
      if (float(i) >= uVignette.z) {
        break;
      }
      float at0 = uStopAt[i - 1].x;
      float at1 = uStopAt[i].x;
      if (lum >= at0) {
        float k = at1 > at0 ? clamp((lum - at0) / (at1 - at0), 0.0, 1.0) : 1.0;
        g = mix(uStopColours[i - 1].rgb, uStopColours[i].rgb, k);
      }
    }
    rgb = mix(rgb, g, uAmounts.x);
  }
  if (uOn1.x > 0.5) {
    rgb = mix(rgb, vec3(dot(rgb, weights)), uAmounts.y);
  }
  if (uOn1.y > 0.5) {
    float spacing = max(uAmounts.w, 1.0);
    float line = 0.5 + 0.5 * cos(fc.y / spacing * 6.2831853);
    rgb *= 1.0 - uAmounts.z * line;
  }
  if (uOn1.z > 0.5) {
    float d = length(uv - 0.5) * 1.41421356;
    float edge = smoothstep(clamp(1.0 - uVignette.y, 0.0, 0.999), 1.0, d);
    rgb = mix(rgb, uVignetteColour.rgb, edge * uVignette.x * uVignetteColour.a);
  }
  if (uOn2.z > 0.5) {
    // Fresh 24 times a second, as film is; less over bright parts.
    vec2 grainCell = floor(fc / max(uGrain.y, 1.0));
    float n = hash(grainCell + floor(uMode.x * 24.0) * vec2(37.0, 17.0)) - 0.5;
    rgb += n * uGrain.x * (1.0 - dot(clamp(rgb, 0.0, 1.0), weights) * 0.6);
  }
  rgb = clamp(rgb, 0.0, 1.0);
  fragColor = outside ? vec4(0.0, 0.0, 0.0, 1.0) : vec4(rgb * c.a, c.a);
}
