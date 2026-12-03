// The dashboard themes' moving backgrounds, one function per theme, compiled when the app needs them
// (Sources/EdgeCore/LiveScene.swift). Each keeps the composition and colours of the theme's image,
// drawn by the code of the same name in scripts/theme-backgrounds.
//
// A scene gets `x` and `y` in heights of the Edge (0…3.56 and 0…1 from the top left) and `t` in
// seconds, and returns a colour. Text stands on these pictures, so keep their brightness within the
// images': DashboardThemeTests checks the contrast.
#include <metal_stdlib>
using namespace metal;

struct Frame {
  float time;
  float opacity;
};

struct Pixel {
  float4 position [[position]];
  float2 uv;
};

vertex Pixel screen(uint id [[vertex_id]]) {
  float2 uv = float2((id << 1) & 2, id & 2);
  return {float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv};
}

// MARK: - Colour and noise

static float3 rgb(uint hex) { return float3(hex >> 16 & 0xFF, hex >> 8 & 0xFF, hex & 0xFF) / 255; }

/// Colour at `t` along evenly spaced stops.
template <typename Stops> static float3 ramp(thread const Stops &stops, float t) {
  const int last = sizeof(Stops) / sizeof(uint) - 1;
  float at = saturate(t) * last;
  int i = min(int(at), last - 1);
  return mix(rgb(stops[i]), rgb(stops[i + 1]), at - i);
}

/// `smoothstep` that may run downwards.
static float ease(float a, float b, float v) {
  float t = saturate((v - a) / (b - a));
  return t * t * (3 - 2 * t);
}

static float sq(float v) { return v * v; }

static uint scramble(int x, int y, int seed) {
  uint h = uint(x) * 0x9E3779B1u ^ uint(y) * 0x85EBCA77u ^ uint(seed) * 0xC2B2AE3Du;
  h ^= h >> 15;
  h *= 0x2C1B3C6Du;
  h ^= h >> 12;
  h *= 0x297A2D39u;
  return h ^ h >> 15;
}

/// The same value in 0..<1 for the same cell.
static float hash(int x, int y, int seed) { return float(scramble(x, y, seed) >> 8) / 16777216; }

/// Four of them, for little more than the price of one.
static float4 hash4(int x, int y, int seed) {
  uint h = scramble(x, y, seed), g = h * 0x9E3779B1u;
  g = (g ^ g >> 15) * 0x2C1B3C6Du;
  g ^= g >> 13;
  return float4(h & 0xFFFF, h >> 16, g & 0xFFFF, g >> 16) / 65536;
}

static float2x2 turned(float a) { return float2x2(float2(cos(a), sin(a)), float2(-sin(a), cos(a))); }

/// Distance to the line from `a` to `b`, and how far along it the nearest point is.
static float2 segment(float2 p, float2 a, float2 b) {
  float2 ab = b - a;
  float along = saturate(dot(p - a, ab) / max(dot(ab, ab), 1e-6));
  return float2(length(p - a - ab * along), along);
}

struct Scene {
  texture2d<float> image;
  texture2d<float> grid;
  float2 uv;
  /// Pixels of the full-size picture, so half-size scenes have the same proportions.
  float2 px;
  float x, y, t;

  float noise(float2 p, int seed) const {
    float2 i = floor(p), f = p - i;
    float2 u = f * f * f * (f * (f * 6 - 15) + 10);
    float4 corners = grid.read(uint2((int2(i) + seed * int2(37, 101)) & 255));
    return mix(mix(corners.x, corners.y, u.x), mix(corners.z, corners.w, u.x), u.y);
  }

  /// Layered noise, roughly 0…1. `footprint` is how many cells a pixel spans: layers too fine for it
  /// are left out, as they would only flicker.
  float fbm(float2 p, int octaves, int seed, float footprint = 0) const {
    float sum = 0, amplitude = 0.5, total = 0;
    for (int o = 0; o < octaves; o++) {
      sum += amplitude * (footprint > 0 ? mix(0.5, noise(p, seed + o * 13), saturate(1.6 - footprint * 3)) : noise(p, seed + o * 13));
      total += amplitude;
      amplitude *= 0.5;
      footprint *= 2.03;
      p = p * 2.03 + float2(17.1, 9.2);
    }
    return sum / total;
  }

  /// 0…1, highest in thin winding lines.
  float ridged(float2 p, int octaves, int seed, float footprint = 0) const {
    float sum = 0, amplitude = 0.5, total = 0;
    for (int o = 0; o < octaves; o++) {
      float ridge = 1 - abs(2 * noise(p, seed + o * 13) - 1);
      sum += amplitude * (footprint > 0 ? mix(0.5, ridge, saturate(1.6 - footprint * 3)) : ridge);
      total += amplitude;
      amplitude *= 0.5;
      footprint *= 2.07;
      p = p * 2.07 + float2(11.3, 5.7);
    }
    return sum / total;
  }

  /// Twinkling stars, one to a cell of `cell`² pixels with the chance `density`.
  float stars(float2 at, float cell, float density, int seed) const {
    float2 n = floor(at / cell);
    float4 h = hash4(int(n.x), int(n.y), seed);
    if (h.x >= density) return 0;
    float2 star = (n + 0.16 + 0.68 * h.yz) * cell;
    float magnitude = sq(sq(h.w)) * h.w, pace = fract(h.w * 61);
    float twinkle = 0.72 + 0.28 * sin(t * (0.4 + 1.8 * pace) + pace * 97);
    return (0.25 + 0.75 * magnitude) * exp(-length_squared(at - star) / (0.5 + 1.6 * magnitude)) * twinkle;
  }

  float3 starfield(float amount, int seed) const {
    return (float3(0.88, 0.92, 1) * stars(px, 17, 0.35, seed) * 0.5 + float3(1, 0.95, 0.88) * stars(px, 120, 0.5, seed + 5) * 0.9) * amount;
  }

  float3 picture(float2 at, float blur = 0) const {
    constexpr sampler s(filter::linear, mip_filter::linear, address::mirrored_repeat);
    return image.sample(s, at, level(blur)).rgb;
  }

  /// The image carried along by `flow` (in heights per second) without ever leaving its place: two
  /// copies move and start over in turns, each while it can't be seen.
  float3 carried(float2 flow, float seconds, float offset) const {
    float phase = t / seconds + offset, a = fract(phase), b = fract(phase + 0.5);
    float2 move = flow * seconds / float2(3.5556, 1);
    return mix(picture(uv - move * (a - 0.5)), picture(uv - move * (b - 0.5)), abs(2 * a - 1));
  }

  /// A slow swirling current.
  float2 current(float scale, float speed, int seed) const {
    float2 p = float2(x, y) * scale + float2(t * speed, 0);
    float e = 0.1, v = fbm(p, 2, seed);
    return float2(fbm(p + float2(0, e), 2, seed) - v, v - fbm(p + float2(e, 0), 2, seed)) / e;
  }
};

#define LIVE(name)                                                                                                   \
  static float3 name##Color(Scene s);                                                                                \
  fragment float4 name(Pixel in [[stage_in]], constant Frame &frame [[buffer(0)]],                                    \
                       texture2d<float> image [[texture(0)]], texture2d<float> grid [[texture(1)]]) {                 \
    Scene s = {image, grid, in.uv, in.uv * float2(2560, 720), in.uv.x * 2560 / 720, in.uv.y, frame.time};             \
    /* A touch of grain, so smooth gradients don't band. */                                                           \
    float grain = (hash(int(in.position.x), int(in.position.y), 999) - 0.5) * 2.4 / 255;                              \
    return float4(name##Color(s) + grain, frame.opacity);                                                             \
  }                                                                                                                   \
  static float3 name##Color(Scene s)

/// What a scene of the same name needs as its image, if that isn't the theme's: the parts standing
/// still that would take too long to draw each time.
#define DRAWN_ONCE(name) LIVE(name)

// MARK: - Nature

/// Curtains swaying over the ridge.
LIVE(aurora) {
  float x = s.x, y = s.y, t = s.t;
  const uint sky[] = {0x030713, 0x061425, 0x0A2534};
  float3 c = ramp(sky, y) + float3(0.85, 0.95, 1) * s.stars(s.px, 26, 0.4, 11) * 0.7 * (1 - y);
  const float3 bands[] = {float3(0.64, 1.0, 0x2BE6A0), float3(0.46, 0.8, 0x25D6A8), float3(0.34, 0.7, 0x1FA8D0)};
  for (int i = 0; i < 3 && y < 0.86; i++) {
    int seed = 43 + i * 7;
    float bottom = bands[i].x + 0.30 * (s.fbm(float2(x * 0.9 + t * 0.014, 0.5 + t * 0.022), 3, seed) - 0.5) + 0.05 * sin(x * 5.1 + i * 2 + t * 0.16);
    float rise = bottom - y;
    if (rise < -0.02) continue;
    float envelope = ease(-0.02, 0.025, rise) * exp(-max(rise, 0.0) * 5.2);
    float rays = 0.45 + 0.75 * s.fbm(float2(x * 16 + rise * 0.8 + t * 0.22, 3 + t * 0.20), 3, seed + 3);
    float patches = 0.25 + 0.75 * ease(0.30, 0.62, s.fbm(float2(x * 1.1 + 4 - t * 0.035, 9 + t * 0.05), 2, seed + 5));
    c += mix(rgb(uint(bands[i].z)), rgb(0x9A63F5), saturate(rise * 2.2)) * envelope * rays * patches * bands[i].y * 0.46;
  }
  if (y < 0.63) return c;
  float far = 0.80 - 0.16 * s.fbm(float2(x * 1.7, 1), 6, 70), near = 0.95 - 0.20 * s.fbm(float2(x * 2.3 + 8, 2), 6, 80);
  c = mix(c, rgb(0x07202B), ease(far - 0.0015, far + 0.0015, y));
  return mix(c, rgb(0x030B12), ease(near - 0.0015, near + 0.0015, y));
}

/// Mist drifting between the ridges, and a few fireflies.
LIVE(forest) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv);
  float banks = s.fbm(float2(x * 0.8 - t * 0.022, y * 2.6 + t * 0.004), 4, 1), wisps = s.fbm(float2(x * 1.9 - t * 0.04, y * 5 + banks * 2), 4, 2);
  float mist = ease(0.40, 0.78, banks * 0.6 + wisps * 0.4) * ease(0.02, 0.3, y) * ease(1.0, 0.45, y);
  c = mix(c, rgb(0x6E9583) * 0.80, mist * 0.42);
  for (int i = 0; i < 14 && y > 0.55; i++) {
    float2 seed = hash4(i, 1, 7).xy;
    float h = seed.x, k = seed.y, pace = 0.05 + 0.05 * h;
    float2 at = float2(3.556 * h + 0.12 * sin(t * pace * 2.3 + k * 40), 0.62 + 0.32 * k + 0.05 * sin(t * pace * 3.1 + h * 30));
    float lit = sq(sq(0.5 + 0.5 * sin(t * (0.5 + 0.5 * k) + h * 50))), d = length(float2(x, y) - at);
    c += rgb(0xD8F28A) * lit * (exp(-sq(d * 420)) * 0.8 + exp(-d * 90) * 0.22);
  }
  return c;
}

/// Swell coming in under the moon.
LIVE(ocean) {
  float x = s.x, y = s.y, t = s.t;
  const float horizon = 0.34, moon = 2.35;
  if (y < horizon) {
    const uint sky[] = {0x061320, 0x0D2C40, 0x1E5568};
    float3 c = ramp(sky, y / horizon) + rgb(0x9FD8E0) * 0.22 * exp(-sq(length(float2((x - moon) * 0.7, y - horizon)) / 0.34));
    float cloud = ease(0.50, 0.75, s.fbm(float2(x * 1.1 + t * 0.008, y * 7), 5, 20)) * ease(0, 0.2, y);
    return mix(c, rgb(0x0A2232), cloud * 0.6);
  }
  float d = y - horizon, depth = 0.10 / (d + 0.02), span = 0.10 / sq(d + 0.02) / 720;
  float swell = s.fbm(float2(x * 2.2 * (0.6 + depth * 0.4) + t * 0.02, depth * 9 + t * 0.30), 5, 21, span * 9);
  float2 waves = float2(x * 6 * (0.5 + depth * 0.5), depth * 26);
  float chop = 0.5 * (s.ridged(waves + float2(t * 0.14, t * 0.75), 4, 25, span * 26) + s.ridged(waves * 1.1 + float2(7 - t * 0.18, t * 0.42), 4, 26, span * 28));
  const uint water[] = {0x1B5065, 0x0C3347, 0x061D2C, 0x03101A};
  float3 c = ramp(water, d / (1 - horizon)) * (0.75 + 0.6 * swell);
  c += rgb(0x3F9DB5) * pow(chop, 5) * 0.40;
  float path = exp(-sq((x - moon) / (0.10 + d * 0.55)));
  c += rgb(0xCDEFF0) * path * ease(0.585, 0.84, chop * 0.6 + swell * 0.5) * 0.55 * (1 - 0.5 * d);
  return mix(c, rgb(0x1E5568), exp(-d * 60) * 0.6) + rgb(0x9FD8E0) * 0.20 * exp(-sq((x - moon) * 0.7 / 0.34) - d * 26);
}

/// Sunlight rippling over the floor.
static float caustic(float2 p, float t, int seed) {
  int2 c = int2(floor(p));
  float f1 = 9, f2 = 9;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      int2 n = c + int2(i, j);
      float2 h = hash4(n.x, n.y, seed).xy;
      float2 at = float2(n) + 0.5 + 0.40 * float2(sin(t * (0.35 + 0.3 * h.y) + h.x * 40), cos(t * (0.30 + 0.3 * h.x) + h.y * 40));
      float d = length_squared(p - at);
      if (d < f1) { f2 = f1; f1 = d; } else if (d < f2) { f2 = d; }
    }
  }
  return pow(1 - saturate((sqrt(f2) - sqrt(f1)) * 1.5), 7);
}

LIVE(lagoon) {
  float x = s.x, y = s.y, t = s.t;
  const uint water[] = {0x17706F, 0x0C4C4F, 0x063033, 0x031A1C};
  float3 c = ramp(water, y);
  float2 warp = 1.5 * float2(s.fbm(float2(x * 1.6 + t * 0.05, y * 1.6), 3, 26), s.fbm(float2(x * 1.6 + 5, y * 1.6 + 5 - t * 0.04), 3, 27));
  float light = caustic(float2(x, y * 1.5) * 4.2 + warp, t, 262) * 0.7 + caustic(float2(x, y * 1.5) * 7.5 + warp + t * 0.06, t * 1.3, 264) * 0.35;
  c += rgb(0x8FF2DF) * light * (0.40 * (1 - y) + 0.06);
  float angle = (x - 1.4) / (y + 1.1);
  float shaft = ease(0.48, 0.75, s.fbm(float2(angle * 9 + t * 0.06, 1 + t * 0.05), 3, 28)) * (1 - ease(0.2, 1, y));
  return c + rgb(0x9DEFE2) * shaft * 0.20;
}

/// Haze moving through the valleys and leaves coming down.
LIVE(autumn) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv);
  float banks = s.fbm(float2(x * 0.8 + t * 0.018, y * 3), 4, 3), haze = ease(0.42, 0.75, banks) * ease(0.15, 0.4, y) * ease(1.0, 0.55, y);
  c = mix(c, rgb(0xD49A58) * 0.66, haze * 0.30);
  for (int layer = 0; layer < 3; layer++) {
    float size = 0.26 + 0.12 * layer, near = float(layer) / 2, fall = t * (0.030 + 0.016 * layer);
    float2 p = float2(x - t * 0.02 * (1 + near), y - fall) / size;
    int column = int(floor(p.x));
    p.y += hash(column, layer, 30) * 9;
    int2 cell = int2(column, int(floor(p.y)));
    float h = hash(cell.x, cell.y, 31 + layer), k = hash(cell.x, cell.y, 41 + layer);
    if (h > 0.42) continue;
    float swing = t * (0.7 + 0.6 * k) + k * 50;
    float2 at = fract(p) - float2(0.5 + 0.26 * sin(swing), 0.35 + 0.3 * k + 0.05 * cos(2 * swing));
    // It turns as it swings and shows its edge now and then.
    float2 q = turned(sin(swing) * 0.9 + h * 20) * at * size * (72 - 30 * near);
    q.y /= 0.35 + 0.65 * abs(cos(swing * 0.7 + h * 9));
    float leaf = length(float2(q.x, q.y * (1.9 + 0.8 * q.x)));
    float vein = 1 - 0.25 * ease(0.10, 0.02, abs(q.y));
    float soft = 0.10 + 0.25 * (layer == 2 ? 1 : 0);
    float3 colour = mix(rgb(0xC4521E), rgb(0xE0A23A), k) * (0.50 + 0.22 * near) * vein;
    c = mix(c, colour, ease(1 + soft, 1 - soft, leaf) * 0.85);
  }
  return c;
}

// MARK: - Sky

/// Clouds lit from below or above, drifting to the left.
struct Clouds {
  float3 sky, lit, shade, glow;
  float2 sun;
  float amount, stretch, strength, gain, speed;
  int seed;

  float density(thread const Scene &s, float2 p, float warp) const {
    return s.fbm(float2(p.x * 0.95 + 0.8 * warp + s.t * speed, p.y * stretch + 0.5 * warp), 6, seed + 7);
  }

  float3 color(thread const Scene &s) const {
    float2 p = float2(s.x, s.y);
    float near = length((p - sun) * float2(0.6, 1));
    float3 c = sky + glow * strength * exp(-near * 3.2);
    float warp = s.fbm(float2(p.x * 0.9 + s.t * speed * 0.6, p.y * stretch * 0.7 + s.t * speed * 0.35), 3, seed);
    float d = density(s, p, warp), cloud = ease(0.62 - 0.22 * amount, 0.84 - 0.16 * amount, d);
    float2 to = sun - p;
    float toward = density(s, p + to / max(length(to), 0.05) * 0.035, warp);
    float light = saturate(0.45 + (d - toward) * 7) * (0.55 + 0.45 * exp(-near * 0.9));
    return mix(c, mix(shade, lit, light), cloud * 0.9) * gain;
  }
};

LIVE(azure) {
  const uint sky[] = {0x8FC3EE, 0xB7D9F3, 0xE2F0F9};
  Clouds clouds = {ramp(sky, s.y), rgb(0xFFFFFF), rgb(0xD3E3F0), rgb(0xFFFFFF), float2(2.9, -0.1), 0.75, 2.2, 0.12, 1, 0.036, 35};
  return clouds.color(s);
}

/// Cloud passing in front of the moon.
LIVE(moonlight) {
  float x = s.x, y = s.y, t = s.t;
  const float2 moon = float2(2.55, 0.30);
  const float radius = 0.115;
  float d = length(float2(x, y) - moon);
  const uint sky[] = {0x0B1420, 0x14202F, 0x0A111B};
  float3 c = ramp(sky, y) + float3(0.9, 0.95, 1) * s.stars(s.px, 34, 0.35, 301) * 0.5;
  c += rgb(0x9DB6D6) * 0.34 * exp(-max(d - radius, 0.0) * 4.6);
  float sea = s.fbm((float2(x, y) - moon) * 9 + float2(4, 2), 4, 302);
  c = mix(c, rgb(0xDCE4EC) * (0.74 + 0.36 * sea), ease(radius + 0.002, radius - 0.002, d) * 0.92);
  float warp = s.fbm(float2(x * 0.8 + t * 0.004, y * 2), 3, 303);
  float cloud = ease(0.47, 0.74, s.fbm(float2(x * 0.8 + warp + t * 0.024, y * 3.0 + 0.5 * warp), 6, 304) + 0.16 * (y - 0.45));
  c = mix(c, rgb(0x16202E), cloud * 0.88);
  return c + rgb(0x9FB7D4) * cloud * (1 - cloud) * 4 * 0.32 * exp(-d * 1.5);
}

/// The image's own stars twinkle; now and then one falls.
LIVE(starlight) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv), soft = s.picture(s.uv, 2.5);
  float sky = ease(0.72, 0.60, y), star = saturate(dot(c - soft, float3(4)));
  float4 h = hash4(int(s.px.x / 12), int(s.px.y / 12), 50);
  c += (c - soft) * star * sky * 0.9 * sin(t * (0.5 + 2 * h.x) + h.y * 40);
  // One chance every nine seconds.
  float turn = floor(t / 9), since = t - turn * 9;
  int n = int(turn);
  if (hash(n, 1, 51) < 0.65) {
    float2 from = float2(0.3 + 2.9 * hash(n, 2, 51), 0.04 + 0.22 * hash(n, 3, 51)), way = normalize(float2(hash(n, 4, 51) < 0.5 ? -1 : 1, 0.28 + 0.3 * hash(n, 5, 51)));
    float begun = (since - 1 - 5 * hash(n, 6, 51)) / 0.9;
    if (begun > 0 && begun < 1) {
      float2 head = from + way * begun * 0.75, tail = head - way * 0.26 * sin(begun * M_PI_F);
      float2 near = segment(float2(x, y), tail, head);
      c += float3(0.85, 0.92, 1) * exp(-sq(near.x * 620)) * sq(near.y) * sin(begun * M_PI_F) * 0.9 * sky;
    }
  }
  return c;
}

/// Lightning in and below the moving clouds.
LIVE(storm) {
  float x = s.x, y = s.y, t = s.t;
  const uint sky[] = {0x141823, 0x262B3A, 0x3B3F55, 0x20222E};
  Clouds clouds = {ramp(sky, y), rgb(0x585D78), rgb(0x12151E), rgb(0x8F88D8), float2(2.48, 0.25), 1.5, 2.0, 0.18, 0.9, 0.020, 39};
  float3 c = clouds.color(s);
  // Each of two cells may strike once in its turn, flickering twice and dying away.
  for (int i = 0; i < 2; i++) {
    float length = 11 + 6 * i, turn = floor(t / length + 0.37 * i), since = (t / length + 0.37 * i - turn) * length;
    int n = int(turn);
    if (hash(n, i, 61) > 0.75) continue;
    float begun = since - 1 - 6 * hash(n, i, 62);
    if (begun < 0 || begun > 2.5) continue;
    float power = (exp(-begun * 7) + 0.7 * exp(-max(begun - 0.32, 0.0) * 4) * step(0.32, begun)) * ease(0, 0.04, begun);
    float at = (i == 0 ? 2.1 : 0.4) + 0.9 * hash(n, i, 63), depth = 0.55 + 0.5 * hash(n, i, 64);
    float2 wander = float2(s.fbm(float2(y * 5, n * 3.7), 5, 65 + i), s.fbm(float2((y + 0.004) * 5, n * 3.7), 5, 65 + i)) - 0.5;
    float bend = at + 0.42 * wander.x * ease(-0.1, 0.3, y) + 0.06 * y, slope = 0.42 * (wander.y - wander.x) / 0.004;
    float d = abs(x - bend) / sqrt(1 + slope * slope * 0.6), above = ease(depth, depth - 0.12, y);
    float branch = at + 0.42 * wander.x + (y - 0.35) * (hash(n, i, 66) < 0.5 ? -0.5 : 0.5) + 0.10 * (s.fbm(float2(y * 14, n * 5.1), 3, 68) - 0.5);
    float side = exp(-sq(abs(x - branch) * 900)) * ease(0.35, 0.36, y) * ease(0.62, 0.40, y) * 0.5;
    c += rgb(0xCFC9FF) * power * above * (exp(-sq(d * 480)) * 0.9 + side + exp(-d * 60) * 0.18);
    c += rgb(0x8F88D8) * power * exp(-sq((x - at) / 0.75)) * ease(0.9, 0.0, y) * 0.20;
  }
  return c;
}

/// A street light out of focus, or a car's.
static float3 lamp(float2 p, float t, int i, bool drives) {
  const uint colours[] = {0xF2A65A, 0xE8C27A, 0x6FB7C9, 0xD86A55, 0x8FC7B8};
  float4 h = hash4(i, 0, 80);
  float r = 0.020 + 0.044 * h.x, way = drives ? t * (0.004 + 0.006 * h.y) * (h.z < 0.5 ? -1 : 1) : 0;
  float d = length(p - float2(fract(h.y * 5 + way) * 4 - 0.2, 0.46 + 0.2 * (h.z + h.w - 1)));
  if (d > r + 0.06) return 0;
  float glow = ease(r, r - 0.003, d) * (0.8 + 0.5 * ease(r - 0.006, r, d)) + 0.22 * exp(-max(d - r, 0.0) * 60);
  return rgb(colours[i % 5]) * (0.11 + 0.17 * h.w) * glow;
}

DRAWN_ONCE(rainStill) {
  const uint night[] = {0x0B171E, 0x14272F, 0x1B323A, 0x0C171C};
  float2 p = float2(s.x, s.y);
  float3 c = ramp(night, s.y) * (0.8 + 0.45 * s.fbm(p * float2(1.3, 2), 4, 79));
  for (int i = 0; i < 52; i++) c += lamp(p, 0, i + 100, false);
  return c;
}

/// Street lights through a wet window: drops gather, run and leave trails.
LIVE(rain) {
  float x = s.x, y = s.y, t = s.t;
  float2 p = float2(x, y), bend = 0;
  float shine = 0, clear = 0;
  // Beads resting on the glass, growing and gone again.
  for (int layer = 0; layer < 2; layer++) {
    float size = layer == 0 ? 0.030 : 0.015;
    int2 cell = int2(floor(p / size));
    float4 h = hash4(cell.x, cell.y, 70 + layer);
    float life = fract(t * (0.02 + 0.03 * h.y) + h.x * 7), r = (0.10 + 0.24 * pow(h.y, 3)) * ease(0, 0.15, life) * ease(1, 0.85, life);
    float2 d = fract(p / size) - 0.5 - 0.22 * (h.zw * 2 - 1);
    float inside = ease(r, r * 0.6, length(d)) * step(h.x, 0.7);
    bend += d / max(r, 0.01) * inside * 0.05;
    shine += inside * (0.10 + 0.9 * ease(0.45 * r, 0.1 * r, length(d - float2(-0.3, -0.35) * r)));
  }
  // Running drops, one to a lane.
  for (int layer = 0; layer < 2; layer++) {
    float lane = layer == 0 ? 0.085 : 0.055;
    int column = int(floor(x / lane));
    float h = hash(column, layer, 76), k = hash(column, layer, 77), length = 1.5 + 1.5 * k;
    float run = t * (0.06 + 0.10 * h) + h * 20, turn = floor(run / length);
    if (hash(column, int(turn), 78 + layer) > 0.65) continue;
    // Drops stick and let go.
    float way = run - turn * length, head = way + 0.05 * sin(way * 19 + h * 9) - 0.1;
    float wobble = 0.18 * sin(y * 13 + h * 40) + 0.10 * sin(y * 31 + k * 40);
    float2 d = float2((fract(x / lane) - 0.5 - wobble * 0.6) * lane, y - head);
    float r = 0.0066 + 0.0030 * k, drop = ease(r, r * 0.55, metal::length(d * float2(1, d.y < 0 ? 0.62 : 1)));
    float trail = ease(r * 0.62, r * 0.3, abs(d.x)) * ease(-0.32, -0.02, d.y) * step(d.y, 0);
    bend += d / r * drop * 0.06 + float2(d.x / r * trail * 0.03, 0);
    shine += drop * (0.45 + 0.9 * ease(r * 0.36, 0, metal::length(d - float2(-0.3, -0.35) * r)));
    clear = max(clear, trail);
  }
  float2 q = p - bend;
  float3 c = s.picture(q / float2(3.5556, 1));
  for (int i = 0; i < 9; i++) c += lamp(q, t, i + 40, true);
  return c * (1 + clear * 0.12) + rgb(0x9FC6D0) * clear * 0.07 + rgb(0xB4D4DC) * shine * 0.20;
}

DRAWN_ONCE(snowfallStill) {
  float x = s.x, y = s.y;
  const uint sky[] = {0x22313F, 0x40566A, 0x64809A};
  const uint pines[] = {0x54708A, 0x3B5268, 0x273A4B, 0x162430, 0x0B131B};
  float3 c = ramp(sky, y * 1.3);
  for (int i = 0; i < 5; i++) {
    float d = float(i) / 4, spacing = 0.018 + 0.085 * d * d;
    float base = 0.44 + 0.50 * d - 0.16 * (1 - 0.4 * d) * (s.fbm(float2(x * 0.8 + i * 3.7, 1), 3, 330 + i) - 0.4);
    float top = base;
    for (int k = -2; k <= 2; k++) {
      int cell = int(floor(x / spacing)) + k;
      float centre = (cell + 0.2 + 0.6 * hash(cell, i, 335)) * spacing, tall = spacing * (1.5 + 2.4 * hash(cell, i, 336));
      float down = abs(x - centre) / spacing * tall * 2.0, tier = tall * 0.13;
      top = min(top, base - tall + down - 0.45 * tier * fract(down / tier));
    }
    float mist = ease(0, 0.16, y - base) * (1 - d) * 0.65, lying = exp(-max(y - top, 0.0) * (260 - 130 * d)) * (0.30 + 0.25 * d);
    c = mix(c, mix(mix(ramp(pines, d), rgb(0xC3D8E6), lying), rgb(0x7A97AE), mist), ease(top - 0.0015, top + 0.0015, y));
  }
  return c * 0.82;
}

/// Snow coming down on a pine wood.
LIVE(snowfall) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv);
  // Nearer flakes are larger, fall faster and are out of focus.
  for (int layer = 0; layer < 6; layer++) {
    float near = float(layer) / 5, size = 0.030 + 0.14 * near * near, wind = t * (0.008 + 0.018 * near);
    float2 p = float2(x + wind + 0.02 * sin(t * 0.3 + layer), y - t * (0.035 + 0.085 * near)) / size + layer * 7.3;
    int2 cell = int2(floor(p));
    float2 seed = hash4(cell.x, cell.y, 340 + layer).xy;
    float h = seed.x, k = seed.y;
    if (hash(cell.x, cell.y, 360 + layer) > 0.6) continue;
    float2 d = (fract(p) - 0.5 - float2(0.08 * sin(t * (0.5 + k) + h * 40) + 0.6 * (k - 0.5), 0.7 * (h - 0.5))) * size;
    float r = 0.0011 + 0.0062 * near * near * (0.5 + 0.5 * k), soft = 0.35 + 0.5 * near;
    c += rgb(0xEAF4FB) * ease(r * (1 + soft), r * (1 - soft), length(d)) * (0.60 - 0.38 * near) * (0.4 + 0.6 * k);
  }
  return c;
}

// MARK: - Space

/// Gas flowing slowly, stars twinkling through it.
LIVE(nebula) {
  float2 flow = s.current(1.3, 0.006, 1) * 0.011;
  float3 c = s.carried(flow, 26, s.noise(float2(s.x, s.y) * 1.1, 2));
  float breath = s.fbm(float2(s.x * 1.3 - s.t * 0.02, s.y * 1.3 + s.t * 0.015), 3, 3);
  return c * (0.86 + 0.26 * breath) + s.starfield(0.55, 21);
}

/// The spiral turns; the stars in front of it stand still.
LIVE(galaxy) {
  float2 p = turned(-0.32) * float2(s.x - 2.15, s.y - 0.48) / float2(1, 0.46);
  p = turned(s.t * 0.016) * p;
  float u = p.x, v = p.y, r = length(p), a = atan2(v, u);
  float3 c = rgb(0x05050D) + s.starfield(1, 400);
  if (r > 1.8) return c;
  float wind = a * 2 - log(r + 0.03) * 5.2 + 1.5 * (s.fbm(p * 3, 4, 402) - 0.5);
  float arm = pow(saturate(0.5 + 0.5 * cos(wind)), 1.8), lane = pow(saturate(0.5 + 0.5 * cos(wind + 1.15)), 6);
  float disc = exp(-r * 2.1) * ease(1.7, 0.7, r), clumps = s.fbm(p * 9, 5, 403);
  float light = disc * (0.14 + arm * (0.35 + clumps)) * (0.55 + 0.45 * ease(0.04, 0.35, r));
  c += mix(rgb(0xFFD9A8), rgb(0x7C93F0), ease(0.05, 0.62, r)) * light;
  c += rgb(0xE77CA8) * disc * arm * ease(0.62, 0.80, clumps) * 1.1;
  c *= 1 - 0.55 * lane * ease(1.1, 0.3, r) * ease(0.06, 0.16, r);
  // The arms' own stars turn with them, but stay round on screen.
  float2 cell = floor(p * 110);
  float4 h = hash4(int(cell.x), int(cell.y), 405);
  float2 off = turned(-s.t * 0.016) * (p - (cell + 0.2 + 0.6 * h.xy) / 110) * float2(720, 720 * 0.46);
  c += float3(0.85, 0.9, 1) * exp(-length_squared(off) / 0.9) * step(h.z, 2.4 * disc * arm) * (0.15 + 0.5 * h.w) * ease(0.08, 0.25, r);
  return c + rgb(0xFFE7C6) * (0.26 * exp(-r * 13) + 0.16 * exp(-r * 5));
}

/// The corona's rays shift and its edge flickers.
LIVE(eclipse) {
  float x = s.x - 1.95, y = s.y - 0.5, t = s.t;
  float r = length(float2(x, y)), radius = 0.235, out = max(r - radius, 0.0);
  float2 way = float2(x, y) / max(r, 1e-4);
  float3 c = rgb(0x050506) + s.starfield(0.6, 410);
  float rays = s.fbm(way * 5 + float2(9, out * 0.7 - t * 0.035), 5, 411), fine = s.fbm(way * 22 + float2(0, out - t * 0.10), 4, 412);
  float reach = 2.2 + 4.2 * (1 - rays) + 1.4 * abs(way.y);
  c += rgb(0xFFD8A6) * exp(-out * reach * 1.6) * (0.30 + 0.55 * rays + 0.35 * fine) * 0.62;
  c += rgb(0xFFF6E6) * exp(-out * 46) * 0.95;
  c += rgb(0xFF6A4A) * exp(-out * 80) * ease(0.60, 0.76, s.fbm(way * 8 + t * 0.02, 3, 413)) * 1.2;
  c = mix(c, rgb(0x040405), ease(radius + 0.0016, radius - 0.0016, r));
  float bead = length(float2(x, y) - radius * float2(cos(-0.72), sin(-0.72)));
  return c + rgb(0xFFF3DC) * (exp(-bead * 60) * 1.4 + exp(-bead * 11) * 0.32 * (0.9 + 0.1 * sin(t * 0.8)));
}

/// The normal of a sphere at this pixel; z is below 0 outside it.
static float3 sphere(float2 p, float2 centre, float radius) {
  float2 n = (p - centre) / radius;
  float rest = 1 - length_squared(n);
  return float3(n, rest > 0 ? sqrt(rest) : -1);
}

/// The Earth turning below, cities and clouds passing.
LIVE(orbit) {
  const float2 centre = float2(1.75, 3.05);
  const float radius = 2.55;
  float x = s.x, y = s.y, t = s.t, out = length(float2(x, y) - centre) - radius, dawn = exp(-sq((x - 2.55) / 0.85));
  float3 c = rgb(0x03060D) + s.starfield(0.8, 450) * (1 - 0.6 * dawn);
  float above = max(out, 0.0);
  c += rgb(0x3C8FE8) * exp(-above * 26) * (0.30 + 0.75 * dawn) + rgb(0xC8E8FF) * exp(-above * 110) * (0.25 + 0.8 * dawn);
  if (out < 0) {
    float3 n = sphere(float2(x, y), centre, radius);
    float2 p = n.xy * 3.2 / (0.3 + n.z) + float2(t * 0.012, 0);
    float land = ease(0.50, 0.54, s.fbm(p * 0.9 + float2(2, 0), 6, 451));
    float2 drift = p + float2(t * 0.005, 0);
    float cloud = ease(0.48, 0.75, s.fbm(float2(drift.x * 1.5 + s.fbm(drift, 3, 452), drift.y * 2.6), 6, 453));
    float3 ground = mix(mix(rgb(0x06162B), rgb(0x0A1C22), land), rgb(0x35597C), cloud * (0.35 + 0.35 * dawn));
    float towns = ease(0.56, 0.74, s.fbm(p * 5, 4, 454)) * pow(s.noise(p * 60, 455), 3) * land * (1 - cloud);
    ground += rgb(0xFFC27A) * towns * 1.5;
    ground += rgb(0x4FA4F0) * exp(out * 20) * (0.22 + 0.65 * dawn) + rgb(0xDDF1FF) * exp(out * 130) * 0.5 * dawn;
    c = mix(c, ground, ease(0, -0.0045, out));
  }
  float sun = length(float2(x - 2.55, y - (centre.y - sqrt(sq(radius) - sq(2.55 - centre.x)))));
  return c + rgb(0xFFF2DC) * (exp(-sun * 34) * 1.1 + exp(-sun * 7) * 0.22);
}

/// The shell of gas keeps spreading.
LIVE(supernova) {
  float2 p = float2(s.x - 2.0, s.y - 0.5);
  float r = length(p);
  float2 flow = p * 0.016 * ease(0.03, 0.12, r) * ease(1.2, 0.5, r) + s.current(2.6, 0.01, 4) * 0.006 * ease(0.9, 0.4, r);
  float3 c = s.carried(flow, 18, 0.6 * s.noise(float2(s.x, s.y) * 2, 5));
  float breath = s.fbm(p * 4 - p / max(r, 0.05) * s.t * 0.05, 3, 6);
  c *= 0.86 + 0.26 * breath;
  return c + float3(0.9, 0.95, 1) * (exp(-r * 90) * 0.5 + exp(-r * 16) * 0.10 * (0.6 + 0.4 * sin(s.t * 1.7))) + s.starfield(0.4, 462);
}

/// Granules simmer and flares stream away.
LIVE(solar) {
  const float2 centre = float2(2.2, 2.28);
  const float radius = 1.92;
  float x = s.x, y = s.y, t = s.t, out = length(float2(x, y) - centre) - radius;
  if (out > 0) {
    float a = atan2(y - centre.y, x - centre.x);
    float sway = 0.10 * (s.fbm(float2(a * 12 + t * 0.03, out * 5 - t * 0.16), 3, 470) - 0.5);
    float streamer = s.fbm(float2((a + sway) * 24, out * 1.6 - t * 0.085), 5, 471);
    float3 c = rgb(0x0E0501) + rgb(0x7A2606) * 0.30 * exp(-out * 2.2);
    c += rgb(0xD2540F) * exp(-out * 7) * 0.42 + rgb(0xFF8C30) * ease(0.42, 0.75, streamer) * exp(-out * 3.4) * 0.62;
    return c + rgb(0xFFC878) * exp(-out * 70) * 0.55;
  }
  float3 n = sphere(float2(x, y), centre, radius);
  float2 p = n.xy * 4.4 / (0.45 + n.z) + float2(t * 0.004, 0);
  float warp = s.fbm(p * 2 + float2(0, t * 0.018), 4, 473);
  float cells = s.fbm(p * 15 + warp * 3 + float2(t * 0.10, -t * 0.07), 4, 474), threads = s.ridged(p * 5 + warp * 4 + t * 0.02, 4, 475);
  float active = s.fbm(p * 1.1 + float2(warp, 0), 5, 476);
  const uint fire[] = {0x5E1803, 0xA83A08, 0xE27418, 0xFFBE58};
  float3 c = ramp(fire, 0.10 + 0.50 * ease(0.3, 0.75, active) + 0.50 * (cells - 0.35) + 0.22 * pow(threads, 3)) * 0.56;
  c += rgb(0xFFA848) * exp(out * 34) * 0.40;
  return mix(rgb(0xEC8E38), c, ease(0, -0.0045, out));
}

// MARK: - Technology

/// Signals running along the traces.
LIVE(circuit) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv), soft = s.picture(s.uv, 4);
  float trace = saturate(dot(c - soft, float3(5)));
  float2 p = float2(x, y);
  float light = 0;
  const float2 ways[] = {float2(1, 0.12), float2(-0.55, 0.83), float2(0.3, -0.95), float2(-1, -0.2)};
  for (int i = 0; i < 4; i++) {
    float bend = 0.5 * s.noise(p * 2.2, 8 + i), front = fract(dot(p, ways[i]) * 0.55 + bend - t * (0.050 + 0.012 * i) + i * 0.31);
    float gate = ease(0.54, 0.74, s.noise(p * 2.6 + float2(i * 9, floor(dot(p, ways[i]) * 0.55 + bend - t * (0.050 + 0.012 * i) + i * 0.31) * 3.3), 14 + i));
    light += gate * exp(-(1 - front) * 26);
  }
  return c + rgb(0x7DFFC8) * trace * light * 0.75;
}

/// Glow of a line at `d` pixels.
static float beam(float d, float width, float halo) { return exp(-sq(d / width)) + exp(-d / halo) * 0.22; }

/// The waves run and drift in and out of step.
LIVE(oscilloscope) {
  float2 px = s.px;
  float t = s.t, x = px.x, y = px.y;
  const uint glass[] = {0x0A2016, 0x07160F, 0x040C08};
  float3 c = ramp(glass, s.y) * (int(y) % 3 == 0 ? 0.80 : 1.06) * (1.25 - 1.5 * (sq(s.uv.x - 0.5) + sq(s.uv.y - 0.5) * 0.8));
  float2 line = abs(fract(px / 80 + 0.5) - 0.5) * 80;
  c = mix(c, rgb(0x3C8F62), 0.20 * max(step(line.x, 0.5), step(line.y, 0.5)));
  if (abs(y - 360) < 5) c = mix(c, rgb(0x3C8F62), 0.35 * step(abs(fract(x / 16 + 0.5) - 0.5) * 16, 0.5));
  // The beam writes from left to right and the glass goes on glowing behind it.
  float behind = fract((x / 2560) - t / 5), fresh = 0.62 + 0.38 * pow(behind, 3) + 0.5 * exp(-(1 - behind) * 60);
  float swell = 0.35 + 0.65 * sq(sin(x / 815 + t * 0.11)), phase = x / 96 - t * 0.55;
  float wave = 190 * sin(phase) * swell, slope = 190 * cos(phase) / 96 * swell;
  c += rgb(0x5CF09A) * beam(abs(y - 360 - wave) / sqrt(1 + slope * slope), 1.8, 14) * 0.60 * fresh;
  float ghost = 190 * sin(phase + 0.35 + 0.15 * sin(t * 0.2)) * swell;
  c += rgb(0x5CF09A) * exp(-sq((y - 360 - ghost) / sqrt(1 + slope * slope) / 1.4)) * 0.15;
  float ring = fmod(x + t * 40, 640.0), decay = exp(-ring / 190), blip = 60 * sin(ring / 41) * decay * ease(0, 12, ring);
  c += rgb(0x58D4E0) * beam(abs(y - 210 - blip) / sqrt(1 + sq(60 / 41.0 * cos(ring / 41) * decay)), 1.6, 12) * 0.40;
  float q = x / 70 - t * 0.35, square = 46 * (sin(q) + sin(3 * q) / 3 + sin(5 * q) / 5 + sin(7 * q) / 7);
  float steep = 46 * (cos(q) + cos(3 * q) + cos(5 * q) + cos(7 * q)) / 70;
  return c + rgb(0xD9E36A) * beam(abs(y - 575 - square) / sqrt(1 + steep * steep), 1.6, 12) * 0.30;
}

/// Light of a block of text from `from` to `to`; `down` is the distance above or below its line.
static float block(float x, float down, float from, float to) {
  float d = length(float2(max(max(from - x, x - to), 0.0), down));
  return ease(1.4, 0, d) * 0.8 + exp(-d / 6) * 0.30;
}

/// Three listings being written, line by line.
LIVE(amberTerminal) {
  float2 px = s.px;
  float t = s.t;
  const uint glass[] = {0x1C1206, 0x150D05, 0x0E0803};
  float3 c = ramp(glass, s.y) * (int(px.y) % 3 == 0 ? 0.80 : 1.06) * (1.25 - 1.5 * (sq(s.uv.x - 0.5) + sq(s.uv.y - 0.5) * 0.8));
  int column = int(floor((px.x - 30) / 850));
  float left = 60 + column * 850, pace = 0.9 + 0.35 * hash(column, 0, 510);
  // The last line but one is being typed; the screen moves up a line at a time.
  float clock = t / pace + 100 * hash(column, 1, 510);
  int written = int(floor(clock)), row = int(floor((px.y - 12) / 22)), line = written - 31 + row;
  float y = px.y - (18 + row * 22), typed = row == 31 ? fract(clock) * 1.3 : 1;
  float down = max(max(-y, y - 9), 0.0);
  float light = 0;
  if (line >= 0 && px.x > left - 20) {
    light += 0.16 * block(px.x, down, left, left + 22);
    if (hash(line, column, 511) > 0.14) {
      float x = left + 46 + 28 * floor(4.99 * s.noise(float2(line * 0.21, column * 7.7), 12));
      int words = 2 + int(5.99 * hash(line, column, 512));
      float end = x + (left + 760 - x) * typed;
      for (int w = 0; w < words; w++) {
        float length = 11 * (2 + floor(7.99 * hash(line, column * 16 + w, 513)));
        if (x + length > left + 760 || x > end) break;
        float tone = hash(line, column * 16 + w, 514);
        if (px.x > x - 24 && px.x < x + length + 24) light += (tone < 0.33 ? 0.20 : tone < 0.66 ? 0.30 : 0.48) * block(px.x, down, x, min(x + length, end));
        x += length + 13;
      }
    }
  }
  return c + rgb(0xFFAE3C) * light;
}

/// Status lights at work, pulses in the lit seams between the racks.
LIVE(dataCenter) {
  float2 px = s.px;
  float t = s.t;
  float3 c = s.picture(s.uv);
  float rack = floor((px.x - 14) / 196), x = px.x - 14 - rack * 196;
  float unit = floor((px.y - 8) / 31), slot = floor((x - 16) / 8);
  if (slot >= 0 && slot < 5) {
    float d = length(float2(x - 20 - slot * 8, px.y - 21 - unit * 31));
    int id = int(rack) * 8 + int(slot);
    float h = hash(id, int(unit), 520), busy = hash(id, int(unit), 521);
    // Some flicker with traffic, some blink slowly, most are steady.
    float lit = busy < 0.30 ? 0.25 + 1.0 * step(0.45, hash(id, int(unit), int(floor(t * (3 + 5 * h) + h * 50)) + 600))
      : busy < 0.45 ? 0.30 + 0.85 * ease(-0.2, 0.2, sin(t * (1.2 + h) + h * 40)) : 1;
    c = mix(c, min(c * max(lit, 1.0), mix(rgb(0x131D2A), c * 1.1, saturate(lit))), ease(6.0, 3.4, d));
  }
  float seam = x < 100 ? abs(x + 9) : abs(x - 187), pulse = fract(s.y * 0.7 + t * 0.16 * (hash(int(round(px.x / 196)), 0, 522) < 0.5 ? 1 : -1) + hash(int(round(px.x / 196)), 1, 522));
  return c + rgb(0x3C92E8) * exp(-sq((pulse - 0.5) * 9)) * (exp(-sq(seam / 3.5)) * 0.50 + exp(-seam / 14) * 0.12);
}

/// Pulses of light running out along the strands.
LIVE(fiber) {
  float3 c = s.picture(s.uv), soft = s.picture(s.uv, 4);
  float strand = saturate(dot(c - soft * 0.8, float3(2.2)));
  float out = s.x / 3.5556, middle = mix(0.80, 0.40, ease(0, 1, out)), spread = 0.065 + 0.62 * pow(out, 1.4);
  float lane = (s.y - middle) / spread, light = 0;
  for (int i = 0; i < 3; i++) {
    float lead = 5 * s.noise(float2(lane * (9 + 4 * i), i * 3.3), 530), phase = s.x * 0.42 - s.t * (0.11 + 0.05 * i) + lead;
    light += exp(-(1 - fract(phase)) * 30) * ease(0.45, 0.65, s.noise(float2(lane * (9 + 4 * i), floor(phase) * 5.3), 533 + i));
  }
  float3 tint = mix(rgb(0x8FB8FF), rgb(0xE08AE0), s.noise(float2(lane * 4, 1), 531));
  // The ends glow in turns.
  float ends = ease(0.45, 0.6, out) * (0.75 + 0.5 * s.noise(float2(s.x, s.y) * 9 + float2(0, s.t * 0.5), 532));
  return mix(c, soft + (c - soft) * ends, ease(0.5, 0.6, out)) + tint * strand * light * 0.85;
}

DRAWN_ONCE(radarStill) {
  float2 p = float2(s.x - 1.78, s.y - 0.5);
  float d = length(p) * 720, a = atan2(p.y, p.x);
  const float turn = 2 * M_PI_F;
  const uint dark[] = {0x072221, 0x041413, 0x030D0D};
  float3 c = ramp(dark, d / 1152);
  float land = s.fbm(float2(s.x * 1.5, s.y * 1.5 + 3), 6, 550);
  c += rgb(0x2E9C86) * exp(-sq((land - 0.53) / 0.004)) * 0.40 + rgb(0x0E4A42) * ease(0.53, 0.56, land) * 0.42;
  float ring = abs(d / 165 - round(d / 165)) * 165, n = round(d / 165);
  if (n > 0) c += rgb(0x4FE0C4) * exp(-sq(ring)) * (int(n) % 2 == 0 ? 0.26 : 0.14);
  float spoke = abs(a / (turn / 12) - round(a / (turn / 12))) * turn / 12 * d, tick = abs(a / (turn / 72) - round(a / (turn / 72))) * turn / 72 * d;
  return c + rgb(0x4FE0C4) * (exp(-sq(spoke)) * 0.10 + exp(-sq(tick)) * 0.26 * step(318, d) * step(d, 330));
}

/// The sweep goes round and lights up the contacts it passes.
LIVE(radar) {
  float2 p = float2(s.x - 1.78, s.y - 0.5);
  float r = length(p), a = atan2(p.y, p.x), t = s.t, d = r * 720;
  const float turn = 2 * M_PI_F, sweep = fract(t / 9) * turn;
  float behind = fract((sweep - a) / turn) * turn, off = min(behind, turn - behind);
  float3 c = s.picture(s.uv) * (0.78 + 0.45 * exp(-behind * 0.9));
  c += rgb(0x36C9A8) * exp(-behind * 1.9) * 0.34 * ease(1.75, 0.2, r);
  if (off < 1) c += rgb(0x8CFFE6) * (exp(-sq(off * d / 1.6)) * 0.6 + exp(-off * d / 12) * 0.12);
  for (int i = 0; i < 16; i++) {
    float4 h = hash4(i, 0, 551);
    float2 contact = float2(3.1 * h.x - 1.55, 0.9 * h.y - 0.45) + t * 0.0008 * (h.zw - 0.5);
    float2 box = abs(p - contact) * 720;
    if (max(box.x, box.y) > 40) continue;
    float since = fract((sweep - atan2(contact.y, contact.x)) / turn), e = length(box), size = 2.5 + 2.5 * h.z;
    float glow = 0.12 + 0.88 * exp(-since * 4);
    c += rgb(0xA8FFE0) * (ease(size + 1, size - 1, e) * 0.8 + exp(-e / 8) * 0.25) * glow;
    if (h.w < 0.4) {
      c += rgb(0xB4E86C) * exp(-sq((max(box.x, box.y) - 11) / 0.9)) * 0.45 * (0.4 + 0.6 * glow);
    }
  }
  return c;
}

/// Nodes drifting about, joined to their neighbours; packets go between them.
static float2 node(int2 cell, float t, int seed) {
  float2 h = hash4(cell.x, cell.y, seed).xy;
  return float2(cell) + 0.5 + 0.36 * float2(sin(t * (0.10 + 0.14 * h.x) + h.y * 40), cos(t * (0.10 + 0.14 * h.y) + h.x * 40));
}

static float3 net(Scene s, float size, int layer, float strength) {
  float2 p = float2(s.x, s.y) / size + layer * 5.3 + float2(s.t * 0.012 * layer, 0);
  int2 cell = int2(floor(p));
  float pixel = size * 720;
  float3 c = 0;
  float2 around[9];
  for (int i = 0; i < 9; i++) around[i] = node(cell + int2(i % 3 - 1, i / 3 - 1), s.t, 560 + layer * 4);
  const int2 links[] = {int2(4, 0), int2(4, 1), int2(4, 2), int2(4, 3), int2(4, 5), int2(4, 6), int2(4, 7), int2(4, 8), int2(1, 3), int2(1, 5), int2(7, 3), int2(7, 5)};
  for (int i = 0; i < 12; i++) {
    float2 a = around[links[i].x], b = around[links[i].y];
    float reach = length(a - b), near = ease(1.45, 0.5, reach);
    float2 d = segment(p, a, b);
    if (near <= 0 || d.x * pixel > 5) continue;
    c += rgb(0x6FB4E8) * exp(-sq(d.x * pixel / 0.95)) * near * 0.40 * strength;
    // The same for every cell that sees this link.
    int2 from = cell + int2(links[i].x % 3 - 1, links[i].x / 3 - 1), to = cell + int2(links[i].y % 3 - 1, links[i].y / 3 - 1);
    bool flipped = from.x > to.x || (from.x == to.x && from.y > to.y);
    int2 first = flipped ? to : from, second = flipped ? from : to;
    float h = hash(first.x * 71 + first.y * 13 + (second.x - first.x) * 3 + second.y - first.y, layer, 568);
    if (h > 0.30 * layer) continue;
    float along = flipped ? 1 - d.y : d.y, packet = fract(s.t * (0.12 + 0.5 * h) + h * 60) * 1.6 - 0.3;
    c += rgb(0xC8F0FF) * exp(-sq((along - packet) * reach * pixel / 5)) * exp(-sq(d.x * pixel / 2)) * near * 0.9;
  }
  for (int i = 0; i < 9; i++) {
    int2 id = cell + int2(i % 3 - 1, i / 3 - 1);
    float d = length(p - around[i]) * pixel;
    if (d > 70) continue;
    float big = pow(hash(id.x, id.y, 565 + layer), 4), r = 1.8 + 5 * big;
    float3 tint = big > 0.3 ? rgb(0xB79CFF) : rgb(0x8AD6F5);
    c += tint * (ease(r + 1, r - 1, d) * (0.45 + 0.45 * big) + exp(-d / (5 + 9 * big)) * (0.12 + 0.30 * big)) * strength;
  }
  return c;
}

DRAWN_ONCE(networkStill) {
  const uint night[] = {0x101A2E, 0x0B1220, 0x070A12};
  return ramp(night, s.y) * (0.7 + 0.6 * s.fbm(float2(s.x, s.y) * 1.1, 3, 561)) + net(s, 0.130, 0, 0.55);
}

LIVE(network) {
  float2 sway = float2(0.010 * sin(s.t * 0.05), 0.016 * sin(s.t * 0.037));
  return s.picture((s.uv - 0.5) * 0.965 + 0.5 + sway) + net(s, 0.220, 1, 1);
}

/// Columns of ones and zeros running down.
LIVE(binary) {
  const uint night[] = {0x071728, 0x050F1C, 0x030810};
  float3 c = ramp(night, s.y);
  int2 cell = int2(floor(s.px / 26));
  float2 at = s.px - (float2(cell) + 0.5) * 26;
  float light = 0, head = 0;
  for (int i = 0; i < 2; i++) {
    float h = hash(cell.x, i, 570), k = hash(cell.x, i, 571), length = 7 + 17 * hash(cell.x, i, 572), run = 30 + length + 14 * k;
    // A column's head moves one cell at a time.
    float way = floor(fract(s.t * (2.2 + 4.5 * h) / run + k * 9) * run) - 2, back = way - cell.y;
    if (back < 0 || back >= length) continue;
    float strength = 0.22 + 0.53 * hash(cell.x, i, 573);
    if (back == 0) head = max(head, min(strength * 1.25, 1.0)); else light = max(light, strength * pow(1 - back / length, 1.3) * 0.75);
  }
  float kind = hash(cell.x, cell.y, 574 + int(floor(s.t * 0.35 + 9 * hash(cell.x, cell.y, 575)))), d;
  if (kind < 0.5) {
    float2 q = at / float2(4.5, 7);
    d = abs(length(q) - 1) * 5.4;
  } else {
    d = min(segment(at, float2(0.5, -7), float2(0.5, 7)).x, segment(at, float2(-3.5, -4), float2(0.5, -7)).x);
  }
  float glyph = ease(1.7, 0.5, d), halo = sq(saturate(1 - length(at) / 13)) * 0.16;
  return c + rgb(0x3FB8EC) * light * (glyph * 0.85 + halo) + rgb(0xC8F2FF) * head * (glyph * 0.9 + halo * 1.4);
}

// MARK: - Futuristic

/// A line of the grid, about as wide on screen near and far; `pixel` is how much `v` changes in one.
static float gridLine(float v, float pixel) { return exp(-sq(abs(v - round(v)) / (pixel * 1.1))) * ease(0.30, 0.08, pixel); }

/// Driving over the grid towards the sun.
LIVE(synthwave) {
  float x = s.x - 1280.0 / 720, y = s.y, t = s.t;
  const float horizon = 0.60;
  if (y < horizon) {
    const uint sky[] = {0x0D0420, 0x24093F, 0x561263, 0xA32475}, sun[] = {0xFFCF4A, 0xFF7A4D, 0xE8308C};
    float3 c = ramp(sky, y / horizon) + float3(1, 0.9, 1) * s.stars(s.px, 30, 0.4, 31) * 0.7 * (1 - y / horizon);
    float d = length(float2(x, y - 0.40)), radius = 0.31;
    c += rgb(0xFF3D9A) * 0.30 * exp(-max(d - radius, 0.0) * 5);
    // The cuts sink slowly.
    float down = (y - 0.36) / 0.24, stripe = fract(down * 6 - t * 0.10), edge = 0.14 + 0.30 * down;
    float cut = step(0, down) * ease(0, 0.02, stripe) * ease(edge + 0.02, edge, stripe);
    c = mix(c, ramp(sun, (y - 0.09) / 0.5) * 0.86, ease(radius + 0.002, radius - 0.002, d) * (1 - cut));
    float ridge = horizon - 0.11 * s.fbm(float2(abs(x) * 5 + 3, x < 0 ? 4 : 5), 5, 33) * ease(0.30, 0.9, abs(x)) * 1.5;
    return mix(c, rgb(0x1B0733), ease(ridge - 0.0015, ridge + 0.0015, y));
  }
  float below = y - horizon, depth = 0.06 / (below + 0.004);
  float3 c = mix(rgb(0x5A1268), rgb(0x10041F), ease(0, 0.22, below));
  float across = gridLine(x * depth * 24, length(float2(depth, x * depth * depth / 0.06)) * 24 / 720);
  float along = gridLine(depth * 8 + t * 0.45, depth * depth / 0.06 * 8 / 720);
  c += rgb(0xFF3FD0) * saturate(across + along) * 0.62 * ease(0, 0.06, below);
  return c + rgb(0xFF6BC0) * exp(-below * 70) * 0.7;
}

/// Signs flicker and their reflections ripple.
LIVE(neonCity) {
  float x = s.x, y = s.y, t = s.t;
  const float shore = 560.0 / 720;
  if (y > shore) {
    float d = (y - shore) / (1 - shore);
    float ripple = s.noise(float2(x * 7 + t * 0.35, y * 60 - t * 1.4), 1) + s.noise(float2(x * 15 - t * 0.5, y * 110 - t * 2.2), 2) - 1;
    float3 c = s.picture(s.uv + float2(ripple * (0.002 + 0.006 * d), ripple * 0.003 * d));
    return c * (1 + 0.30 * ripple);
  }
  float3 c = s.picture(s.uv), soft = s.picture(s.uv, 3);
  // Windows go on and off, a few signs buzz. Both are small and brighter than what is around them.
  float bright = max(c.r, max(c.g, c.b)), colourful = ease(0.30, 0.55, bright - min(c.r, min(c.g, c.b)));
  int2 block = int2(floor(s.px / float2(10, 12)));
  float h = hash(block.x, block.y, 611), off = ease(0.15, -0.15, sin(t * (0.05 + 0.12 * h) + h * 80));
  float around = max(soft.r, max(soft.g, soft.b));
  c = mix(c, min(c, soft * 0.8), ease(0.02, 0.06, bright - around) * ease(0.32, 0.22, around) * off);
  float part = s.noise(s.px / 170, 613), buzz = 0.92 + 0.08 * sin(t * 2.3 + part * 40);
  buzz -= 0.45 * ease(0.60, 0.66, part) * step(0.86, hash(int(floor(t * 7)), int(part * 5), 614));
  return c * mix(1, buzz, colourful * ease(0.36, 0.44, y));
}

/// Colours sliding over the foil.
LIVE(hologram) {
  float2 p = float2(s.x, s.y);
  float t = s.t;
  float wx = s.fbm(p * 0.8 + float2(t * 0.012, 3), 3, 620), wy = s.fbm(p * 0.8 + float2(7, -t * 0.014), 3, 621);
  float film = s.fbm(p * 0.9 + 2.2 * float2(wx, wy), 3, 622) * 4.2 + p.x * 0.35 + t * 0.018;
  float a = film * 2 * M_PI_F;
  float3 colour = float3(0.52 + 0.42 * cos(a), 0.56 + 0.36 * cos(a + 2.2), 0.76 + 0.24 * cos(a + 4.0));
  float crease = pow(s.ridged(p * 1.1 + float2(wx, wy), 3, 623), 3);
  return colour * (0.14 + 0.34 * crease) + rgb(0x0B0D16) * 0.7;
}

/// Stars streaming past.
LIVE(hyperspace) {
  float2 p = float2(s.x - 1.78, s.y - 0.5);
  float r = length(p) + 0.0001, a = atan2(p.y, p.x);
  float3 c = mix(rgb(0x0E2350), rgb(0x02040C), ease(0, 0.9, r));
  const float sectors[] = {420, 900, 1500};
  for (int i = 0; i < 3; i++) {
    float at = (a + M_PI_F) / (2 * M_PI_F) * sectors[i], across = abs(fract(at) - 0.5) * 2;
    int lane = int(floor(at));
    if (hash(lane, i, 630) > 0.5) continue;
    float h = hash(lane, i, 631), k = hash(lane, i, 632);
    // Speeding up on the way out.
    float way = fract(h + s.t * (0.07 + 0.10 * k)), start = 0.05 + 2.2 * way * way, length = (0.06 + 0.5 * k) * (0.08 + start);
    float along = (r - start) / length;
    if (along <= 0 || along >= 1) continue;
    // Too narrow to draw near the middle.
    float width = r * 2 * M_PI_F / sectors[i] * 720, thin = ease(1, 0.1, across * max(1.0, width / 5.2)) * ease(0.6, 1.8, width);
    c += mix(rgb(0x6FA4FF), rgb(0xF2F7FF), along) * thin * along * (0.25 + 0.75 * hash(lane, i, 633)) * 0.85 * ease(0, 0.08, way) * ease(1, 0.9, way);
  }
  return c + rgb(0xBFD8FF) * (0.75 * exp(-r * 18) + (0.20 + 0.015 * sin(s.t * 0.9)) * exp(-r * 4.5));
}

/// Containment rings turning around the core.
LIVE(reactor) {
  float2 p = float2(s.x - 1.78, s.y - 0.5);
  float r = length(p), d = r * 720, a = atan2(p.y, p.x), t = s.t;
  const float turn = 2 * M_PI_F;
  float spokes = 0.75 + 0.25 * ease(0.02, 0.05, abs(sin((a + t * 0.02) * 6)));
  float pulse = 1 + 0.10 * sin(t * 1.1) * exp(-r * 2) + 0.10 * exp(-sq((r - fract(t * 0.16) * 2.2) / 0.09)) * ease(1, 0.6, fract(t * 0.16));
  float3 c = rgb(0x03090E) + rgb(0x1A86A0) * (0.55 * exp(-r * 3.2) + 0.12 * exp(-r * 0.9)) * spokes * pulse;
  int inner = int(floor((d - 46) / 48));
  for (int k = max(inner, 1); k <= min(inner + 1, 25); k++) {
    float4 one = hash4(k, 0, 640), two = hash4(k, 1, 640);
    float h = one.x, ring = 46 + k * 48 + 8 * (2 * h - 1), speed = (0.03 + 0.10 * one.y) * (k % 2 == 0 ? 1 : -1);
    float angle = a + t * speed, width = float4(1.5, 2.5, 5, 10)[int(3.99 * one.z)], bright = (0.14 + 0.36 * one.w) * exp(-ring / 1100);
    int parts = 1 + int(3.99 * two.x);
    float arcs = 0;
    for (int i = 0; i < parts; i++) {
      float2 arc = hash4(k, 5 + i, 641).xy;
      float past = (abs(fract(angle / turn - arc.x + 0.5) - 0.5) * turn - 0.2 - 0.8 * arc.y / (0.6 + 0.4 * parts)) * ring;
      float off = length(float2(max(past, 0.0), max(abs(d - ring) - width / 2, 0.0)));
      arcs = max(arcs, ease(1.2, 0, off) * 0.85 + exp(-off / 9) * 0.28);
    }
    c += rgb(0x4FE3F5) * bright * arcs;
    if (k % 4 == 1) {
      float ticks = 60 + k * 8, at = (a - t * speed * 0.5) / turn * ticks, n = round(at), reach = int(n + 600) % 5 == 0 ? 26 : 19;
      c += rgb(0x4FE3F5) * 0.20 * exp(-sq(abs(at - n) * turn / ticks * d / 0.9)) * step(ring + 12, d) * step(d, ring + reach);
    }
    if (k % 5 == 3) {
      float past = (abs(fract((a - t * speed * 1.6 - h * 6) / turn + 0.5) - 0.5) * turn - 0.175) * ring, off = length(float2(max(past, 0.0), max(abs(d - ring - 20) - 2, 0.0)));
      c += rgb(0xFF9D5C) * (ease(1.2, 0, off) * 0.42 + exp(-off / 8) * 0.12);
    }
  }
  return c + rgb(0xD8FBFF) * ease(27, 25, d) * 0.85 + rgb(0x9AF2FF) * (exp(-sq((d - 44) / 3)) * 0.65 + exp(-abs(d - 34) / 14) * 0.22 * (1 + 0.3 * sin(t * 1.1)));
}

/// Waves from three sources, each with its own beat.
LIVE(quantum) {
  float x = s.x, y = s.y, re = 0, im = 0;
  const float3 sources[] = {float3(0.72, 0.62, 0.9), float3(1.95, 0.15, -0.35), float3(2.95, 0.74, 0.25)};
  for (int i = 0; i < 3; i++) {
    float r = length(float2(x, y) - sources[i].xy), a = 1 / (0.5 + r * 0.9), phase = r * 58 - s.t * sources[i].z;
    re += a * cos(phase);
    im += a * sin(phase);
  }
  float3 colour = mix(rgb(0x6B4DF2), rgb(0x3FD8C8), 0.5 + 0.5 * sin(x * 2.1 + y * 1.3 + 0.8 + s.t * 0.05));
  return rgb(0x06050F) + rgb(0x14103A) * 0.6 + colour * pow(saturate((re * re + im * im) / 5.5), 1.5) * 0.62;
}

/// Cells of a honeycomb switching on and off in waves.
LIVE(lattice) {
  const float s3 = sqrt(3.0);
  float2 p = s.px / 46;
  float2 ia = round(p / float2(s3, 3)), a = p - ia * float2(s3, 3);
  float2 q = p - float2(s3 / 2, 1.5), ib = round(q / float2(s3, 3)), b = q - ib * float2(s3, 3);
  bool first = length_squared(a) < length_squared(b);
  float2 at = first ? a : b;
  int2 cell = first ? int2(ia) * 2 : int2(ib) * 2 + 1;
  float edge = s3 / 2 - max(abs(at.x), abs(at.x) / 2 + abs(at.y) * s3 / 2);
  float wave = s.fbm(float2(cell) * float2(0.10, 0.13) + float2(s.t * 0.045, s.t * 0.030), 3, 650), own = hash(cell.x, cell.y, 651);
  float on = ease(0.50, 0.72, wave) * (0.25 + 0.75 * (0.5 + 0.5 * sin(s.t * (0.3 + 0.5 * own) + own * 60)));
  float3 c = mix(rgb(0x0E171C), rgb(0x18262D), own * 0.7) * (0.95 - 0.15 * at.y);
  c += rgb(0x35B7C4) * on * 0.44 * (0.45 + 0.55 * ease(0.75, 0, edge));
  // A few amber ones take turns.
  float chance = hash(cell.x, cell.y, 652 + int(floor(s.t / 8 + own * 5))), turn = fract(s.t / 8 + own * 5);
  if (chance > 0.982) c += rgb(0xF2A63E) * 0.42 * ease(0, 0.12, turn) * ease(1, 0.88, turn);
  float rim = ease(0.02, 0.05, edge), light = ease(0.12, 0.05, edge) * rim;
  return mix(rgb(0x05080A), c, rim) + rgb(0x8FE6EC) * light * (0.06 + 0.34 * on);
}

static float chromeHeight(thread const Scene &s, float x, float y) {
  float t = s.t, w1 = s.fbm(float2(x * 0.55 + t * 0.010, y * 0.6 - t * 0.008), 2, 670), w2 = s.fbm(float2(x * 0.5 + 6 - t * 0.011, y * 0.8), 2, 671);
  return 0.62 * sin((x * 0.55 + y * 0.9 + 2.4 * w1) * 4.2 + t * 0.06) + 0.38 * sin((y * 1.3 - x * 0.3 + 2.8 * w2) * 5.6 - t * 0.08);
}

/// Liquid metal, always moving a little.
LIVE(chrome) {
  const float e = 0.003;
  float v = chromeHeight(s, s.x, s.y), nx = (chromeHeight(s, s.x + e, s.y) - v) / e, ny = (chromeHeight(s, s.x, s.y + e) - v) / e;
  const uint studio[] = {0x07090D, 0x12171F, 0x3A4452, 0xB4C2D2, 0x2A313C, 0x0D1015, 0x222933, 0x7E8CA0, 0x10141A};
  return ramp(studio, 0.5 + 0.075 * (ny * 0.85 + nx * 0.45)) * 0.62 + rgb(0x7C6FB0) * 0.025 * saturate(nx * 0.4);
}

/// Filaments writhing in the globe.
LIVE(plasma) {
  float2 p = float2(s.x, s.y);
  float t = s.t;
  float2 warp = float2(s.fbm(p * 1.2 + float2(t * 0.030, 0), 4, 680), s.fbm(p * 1.2 + float2(5, 2 - t * 0.035), 4, 681)) - 0.5;
  float3 c = rgb(0x0A0412) + rgb(0x4A1670) * 0.55 * s.fbm(p * 0.9 + float2(warp.x, t * 0.02), 4, 682);
  const uint tints[] = {0xC05CFF, 0x5CA8FF, 0xFF6FC0};
  for (int i = 0; i < 3; i++) {
    float f = 0.85 + 0.35 * i, d = abs(s.noise((p + 1.5 * warp) * f + float2(i * 9 + t * 0.016 * (i - 1), 3 + t * 0.022), 684 + i) - 0.5);
    float patches = 0.35 + 0.9 * s.fbm(p * 2 + float2(0, t * 0.12 * (i + 1)), 3, 688 + i);
    c += rgb(tints[i]) * (exp(-d * 210) * 0.75 + exp(-d * 34) * 0.26) * patches * (0.92 + 0.08 * sin(t * (2 + i) + p.x * 3));
  }
  return c;
}

// MARK: - Abstract

static float silkHeight(thread const Scene &s, float x, float y) {
  float t = s.t, u = x * cos(0.62) + y * sin(0.62), v = y * cos(0.62) - x * sin(0.62);
  float w1 = s.fbm(float2(u * 0.55 + t * 0.012, v * 0.45 + t * 0.016), 2, 805), w2 = s.fbm(float2(u * 0.8 + 6 - t * 0.010, v * 0.6 + t * 0.014), 2, 806);
  return 0.6 * sin((u + 2.2 * w1) * 4.2 + t * 0.05) + 0.4 * sin((u * 1.7 + 3.3 * w2 + 0.4 * v) * 4.2 - t * 0.07);
}

/// Folds moving as if in a draught.
LIVE(silk) {
  const float e = 0.003;
  float v = silkHeight(s, s.x, s.y), nx = (silkHeight(s, s.x + e, s.y) - v) / e / 4.2, ny = (silkHeight(s, s.x, s.y + e) - v) / e / 4.2;
  const uint tones[] = {0x070B1A, 0x14235A, 0x2E4C9C, 0x7C98D8};
  return ramp(tones, 0.10 + 0.22 * (v * 0.5 + 0.5) + 0.72 * pow(saturate(0.5 + 0.42 * (nx * 0.85 + ny * 0.5)), 2.2)) * 0.66;
}

/// The glass turns and its colours wander over the wall.
LIVE(prism) {
  float x = s.x, y = s.y, t = s.t;
  const uint wall[] = {0x13121A, 0x0B0B10, 0x070709}, spectrum[] = {0xFF4D5E, 0xFF9A3D, 0xF5E04D, 0x52E08A, 0x45B4FF, 0x6A6BFF, 0xB45CFF};
  float3 c = ramp(wall, y) * (0.8 + 0.4 * s.fbm(float2(x, y), 3, 800));
  const float4 bands[] = {float4(0.35, 0.95, 0.34, 0.30), float4(1.15, 1.12, 0.12, 0.42), float4(1.72, 0.80, 0.46, 0.26), float4(2.45, 1.02, 0.16, 0.40), float4(3.05, 0.88, 0.36, 0.30)};
  for (int i = 0; i < 5; i++) {
    float at = bands[i].x + 0.16 * sin(t * (0.05 + 0.012 * i) + i * 1.9), angle = bands[i].y + 0.09 * sin(t * 0.06 + i * 2.6);
    float across = (x - at) * sin(angle) + (y - 0.5) * cos(angle) + 0.035 * sin(y * 3 + i * 2 + t * 0.12);
    float b = across / (bands[i].z * (0.75 + 0.5 * y) * (1 + 0.12 * sin(t * 0.07 + i))) + 0.5;
    if (b < -0.1 || b > 1.1) continue;
    float soft = ease(-0.1, 0.14, b) * ease(1.1, 0.86, b), glass = 0.60 + 0.55 * s.fbm(float2(b * 5 + i * 7, y * 1.2 + x * 0.3 - t * 0.04), 3, 801);
    c += ramp(spectrum, b) * soft * glass * bands[i].w * 0.95;
  }
  return c;
}

/// Mist between the painted mountains.
LIVE(inkWash) {
  float x = s.x, y = s.y, t = s.t;
  float3 c = s.picture(s.uv);
  float banks = s.fbm(float2(x * 0.7 - t * 0.016, y * 3.2 + t * 0.003), 4, 840), wisps = s.fbm(float2(x * 1.7 - t * 0.028, y * 6 + banks * 1.5), 4, 841);
  float mist = ease(0.42, 0.72, banks * 0.65 + wisps * 0.35) * ease(0.10, 0.40, y);
  return mix(c, rgb(0xEFECE4) * 0.985, mist * 0.62);
}

/// Clouds of colour wandering into each other.
LIVE(bloom) {
  float2 p = float2(s.x, s.y);
  float t = s.t;
  float2 warp = 1.4 * (float2(s.fbm(p * 0.7 + float2(t * 0.015, 0), 2, 860), s.fbm(p * 0.7 + float2(4, t * 0.018), 2, 861)) - 0.5);
  const float3 blobs[] = {float3(0.25, 0.15, 0.62), float3(0.95, 0.95, 0.60), float3(1.55, 0.15, 0.55), float3(2.05, 0.90, 0.60), float3(2.65, 0.20, 0.58), float3(3.35, 0.80, 0.62)};
  const uint colours[] = {0xF0708E, 0x6A4FC8, 0x3A4FB0, 0xF09A78, 0xB04FA0, 0x3F63C8};
  float3 c = rgb(0x24163A);
  float total = 0.6;
  for (int i = 0; i < 6; i++) {
    float2 at = blobs[i].xy + float2(0.30 * sin(t * (0.050 + 0.007 * i) + i * 2.1), 0.24 * cos(t * (0.061 - 0.005 * i) + i * 1.3));
    float weight = exp(-length_squared((p + warp - at) / blobs[i].z)) * 2.2;
    c += rgb(colours[i]) * weight;
    total += weight;
  }
  return c / total * 0.50;
}

/// The wave travels through the printer's dots.
LIVE(halftone) {
  float2x2 turn = turned(0.40);
  const float pitch = 17;
  float2 q = (s.px * turn) / pitch, cell = floor(q) + 0.5, at = turn * cell * pitch / 720;
  float wave = 0.5 + 0.5 * sin(at.x * 1.9 + 2.6 * s.fbm(at * float2(0.7, 0.9) + float2(s.t * 0.018, 0), 2, 890) + at.y * 2.4 - s.t * 0.22);
  float radius = 0.06 + 0.42 * ease(0.08, 1, wave), dot_ = ease(radius + 0.045, radius - 0.045, length(q - cell));
  const uint inks[] = {0x2E7C86, 0x5C4A9C, 0xB8487E, 0xE0805E}, paper[] = {0x14101C, 0x0B0910};
  return mix(ramp(paper, s.y), ramp(inks, at.x / 3.6 + 0.25 * (at.y - 0.5) + 0.06 * sin(s.t * 0.05)) * 0.52, dot_);
}
