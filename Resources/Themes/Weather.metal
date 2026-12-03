// The sky behind the weather widget (Sources/EdgeCore/WeatherScene.swift). It continues Live.metal,
// whose helpers it uses: both are compiled as one.
//
// Everything is measured in points of the card, so drops and flakes are as large on every size. White
// text stands on it, so `dimmed` keeps it dark enough. Drawn after that are only what is thinner than
// a letter, and the sun and moon where nothing is written (`WeatherLayout.opening`).
// WeatherSceneTests checks the contrast.

/// Matches `LiveRenderer.Uniforms`; see `WeatherScene` for what the numbers mean.
struct Weather {
  float2 size, body;
  float time, opacity;
  float elevation, progress, moon, wind;
  float clouds, gloom, fog, rain, snow, lightning;
};

static float luminance(float3 c) { return dot(pow(max(c, 0), 2.2), float3(0.2126, 0.7152, 0.0722)); }

/// Holds back what is brighter than white text can stand on, keeping its hue.
static float3 dimmed(float3 c) {
  const float knee = 0.07, top = 0.15;
  float l = luminance(c);
  if (l <= knee) return c;
  return c * pow((knee + (top - knee) * (1 - exp(-(l - knee) / (top - knee)))) / l, 1 / 2.2);
}

/// A value for the night, for dusk and dawn, for a low sun and for the day.
static float3 byHour(float elevation, float3 night, float3 twilight, float3 low, float3 day) {
  float3 c = mix(night, twilight, ease(-15, -5, elevation));
  c = mix(c, low, ease(-5, 4, elevation));
  return mix(c, day, ease(4, 16, elevation));
}

static float3 clearSky(float down, float elevation) {
  const uint night[] = {0x040713, 0x0A1126, 0x151F3C};
  const uint twilight[] = {0x131A3D, 0x47325A, 0x93493F};
  const uint low[] = {0x1B3D70, 0x4C5580, 0xA5673A};
  const uint day[] = {0x103F78, 0x1B5693, 0x3774AC};
  return byHour(elevation, ramp(night, down), ramp(twilight, down), ramp(low, down), ramp(day, down));
}

/// The sun near the horizon, behind the text, and the light of a high one.
static float beams(Scene s, float2 toward) {
  return s.noise(toward * 3.5 + s.t * 0.06, 601) * s.noise(toward * 7 - s.t * 0.045, 602);
}

static float3 sunlight(Scene s, Weather w) {
  float2 at = w.size * float2(0.12 + 0.76 * w.progress, mix(0.97, 0.62, ease(-3, 12, w.elevation)));
  float2 away = s.px - at;
  float d = length(away), low = ease(-5, 1, w.elevation) * ease(12, 5, w.elevation);
  float3 c = rgb(0xFF8A3C) * low * (ease(28, 25, d) * 0.9 + 0.45 * exp(-max(d - 26, 0.0) / 34) + (0.15 + 0.7 * beams(s, away / max(d, 1.0))) * exp(-d / 190));
  away = s.px - w.body;
  d = length(away);
  return c + rgb(0x5FB0EE) * ease(6, 14, w.elevation) * (0.25 * exp(-d / 110) + 0.75 * beams(s, away / max(d, 1.0)) * exp(-d / 170));
}

/// The bright disc of a high sun or of the moon, where the layout leaves room for it.
static float3 disc(Scene s, Weather w, float3 c, float clear) {
  float2 away = s.px - w.body;
  float d = length(away);
  float sun = ease(6, 14, w.elevation) * clear, moon = ease(-3, -9, w.elevation) * clear;
  if (sun > 0) {
    c += rgb(0xFFD98A) * 0.5 * exp(-sq(d / 21)) * sun;
    c = mix(c, mix(rgb(0xFFF3CF), rgb(0xFFD469), ease(4, 18, d)), ease(18, 16.4, d) * sun);
  }
  if (moon > 0 && d < 60) {
    const float radius = 19;
    float2 q = away / radius;
    float r = d / radius, phase = 2 * M_PI_F * w.moon;
    c += rgb(0x8FA6D8) * 0.5 * (1 - cos(phase)) * 0.35 * exp(-max(d - radius, 0.0) / 9) * ease(60, 35, d) * moon;
    // Lit from the side the sun is on.
    float lit = ease(-0.06, 0.16, dot(float3(q, sqrt(max(1 - r * r, 0.0))), float3(sin(phase), 0, -cos(phase))));
    float3 face = rgb(0xE9EAF0) * (0.80 + 0.20 * ease(0.35, 0.62, s.fbm(q * 1.6 + 5, 3, 610)));
    c = mix(c, mix(rgb(0x141B31), face, lit), ease(1.04, 0.96, r) * moon);
  }
  return c;
}

static float3 cloudy(Scene s, Weather w, float3 c, float flash, thread float &cover) {
  cover = 0;
  if (w.clouds <= 0) return c;
  float2 p = float2(s.px.x / 250 - s.t * (0.012 + 0.07 * w.wind), s.px.y / 135);
  float swirl = s.fbm(p * 1.3 + float2(s.t * 0.008, 0), 3, 621);
  float n = s.fbm(p + 0.7 * swirl, 5, 620), above = s.fbm(p + 0.7 * swirl - float2(0.05, 0.22), 4, 620);
  float from = mix(0.64, 0.0, sq(w.clouds));
  cover = ease(from, from + mix(0.14, 0.30, w.clouds), n);
  float3 bright = byHour(w.elevation, rgb(0x2C3550), rgb(0x8A5F70), rgb(0xB98F7C), rgb(0x84ACDC));
  float3 dark = byHour(w.elevation, rgb(0x0E1426), rgb(0x2E2742), rgb(0x47485F), rgb(0x38506B));
  // A closed sky keeps little of the sunset.
  float grey = 0.75 * ease(0.5, 1, w.clouds);
  bright = mix(bright, byHour(w.elevation, rgb(0x2C3550), rgb(0x565A72), rgb(0x7E8494), rgb(0x94AEC8)), grey);
  dark = mix(dark, byHour(w.elevation, rgb(0x0E1426), rgb(0x23273B), rgb(0x343D50), rgb(0x38506B)), grey);
  float lit = saturate(0.5 + (n - above) * 3.6);
  float3 cloud = mix(dark, bright, lit) * mix(1, 0.42, w.gloom);
  cloud += rgb(0xB9C2FF) * flash * (0.25 + 0.75 * lit);
  return mix(c, cloud, cover * 0.94);
}

static float3 foggy(Scene s, Weather w, float3 c) {
  if (w.fog <= 0) return c;
  float drift = s.t * (0.020 + 0.05 * w.wind);
  float far = s.fbm(float2(s.px.x / 330 - drift, s.px.y / 80 + s.t * 0.010), 4, 630);
  float near = s.fbm(float2(s.px.x / 210 + drift * 1.6, s.px.y / 48 - s.t * 0.014), 4, 631);
  float3 thin = byHour(w.elevation, rgb(0x141A2B), rgb(0x2F2E42), rgb(0x414A5A), rgb(0x3C4C5B));
  float3 thick = byHour(w.elevation, rgb(0x414B66), rgb(0x75697C), rgb(0x8F8C96), rgb(0x8A9EB8));
  c = mix(c, mix(thin, thick, 0.75 * ease(0.34, 0.66, far)), 0.9 * w.fog);
  return mix(c, thick, w.fog * 0.8 * ease(0.46, 0.74, near));
}

/// Streaks in lanes leaning with the wind. Nearer ones are longer, brighter and faster.
static float rainfall(Scene s, Weather w) {
  float sum = 0, lean = 0.05 + 0.45 * w.wind;
  for (int layer = 0; layer < 4 && w.rain > 0; layer++) {
    float near = float(layer) / 3;
    float lane = mix(8, 24, near), gap = mix(90, 210, near), speed = mix(300, 620, near) * mix(0.65, 1, w.rain);
    float across = (s.px.x - s.px.y * lean) / lane;
    int column = int(floor(across));
    float4 h = hash4(column, layer, 640);
    float way = (s.px.y - s.t * speed * (0.85 + 0.3 * h.x)) / gap + h.y * 17;
    float4 k = hash4(column, int(floor(way)), 650 + layer);
    if (k.x > mix(0.10, 0.85, w.rain)) continue;
    float length = mix(13, 38, near) * (0.7 + 0.6 * k.y) * mix(0.6, 1, w.rain);
    // 0 at the tail, 1 at the head.
    float along = (fract(way) * gap - k.z * (gap - length)) / length;
    if (along < 0 || along > 1) continue;
    float aside = (fract(across) - 0.2 - 0.6 * k.w) * lane;
    sum += exp(-sq(aside / mix(0.65, 1.15, near))) * along * ease(1, 0.92, along) * mix(0.20, 0.58, near);
  }
  return sum;
}

static float snowfall(Scene s, Weather w) {
  float sum = 0;
  for (int layer = 0; layer < 6 && w.snow > 0; layer++) {
    float near = float(layer) / 5, size = mix(20, 74, near);
    float2 p = (s.px - s.t * float2((6 + 90 * w.wind) * (0.4 + 0.6 * near), mix(17, 62, near))) / size + layer * 7.3;
    int2 cell = int2(floor(p));
    float4 h = hash4(cell.x, cell.y, 660 + layer);
    if (h.x > 0.25 + 0.5 * w.snow) continue;
    float sway = 0.12 * sin(s.t * (0.5 + h.y) + h.z * 40);
    float2 d = (fract(p) - 0.5 - float2(sway + 0.5 * (h.y - 0.5), 0.6 * (h.z - 0.5))) * size;
    float r = mix(0.8, 2.7, near * near) * (0.7 + 0.6 * h.w), soft = 0.35 + 0.4 * near;
    sum += ease(r * (1 + soft), r * (1 - soft), length(d)) * mix(0.48, 0.29, near) * (0.5 + 0.5 * h.w);
  }
  return sum;
}

/// How bright the lightning is now, and which stroke it is: one at most every 9 seconds, flickering
/// twice and dying away.
static float lightning(Weather w, float t, thread int &stroke) {
  float turn = floor(t / 9), begun = t - turn * 9 - 0.5;
  stroke = int(turn);
  if (w.lightning <= 0 || hash(stroke, 0, 670) > 0.75) return 0;
  begun -= 5 * hash(stroke, 1, 670);
  if (begun < 0) return 0;
  return (exp(-begun * 7) + 0.7 * exp(-max(begun - 0.32, 0.0) * 4) * step(0.32, begun)) * ease(0, 0.04, begun);
}

fragment float4 weather(Pixel in [[stage_in]], constant Weather &weather [[buffer(0)]],
                        texture2d<float> image [[texture(0)]], texture2d<float> grid [[texture(1)]]) {
  Weather w = weather;
  float2 px = in.uv * w.size;
  Scene s = {image, grid, in.uv, px, px.x, px.y, w.time};

  float3 c = clearSky(in.uv.y, w.elevation);
  float open = 1 - ease(0.45, 0.9, w.clouds), night = ease(-5, -14, w.elevation);
  if (open > 0) {
    c += (float3(0.88, 0.92, 1) * s.stars(px, 19, 0.35, 600) * 0.7 + float3(1, 0.95, 0.88) * s.stars(px, 90, 0.5, 605)) * night * open * (1 - 0.6 * in.uv.y);
    c += sunlight(s, w) * open;
  }
  int stroke = 0;
  float flash = lightning(w, w.time, stroke);
  float cover = 0;
  c = cloudy(s, w, c, flash * 0.5, cover);
  c = foggy(s, w, c);

  float bolt = 0;
  if (flash > 0.01 && in.uv.y < 0.8) {
    float way = px.x - w.size.x * (0.15 + 0.7 * hash(stroke, 2, 670));
    way -= 90 * (s.noise(float2(px.y / 80, stroke * 3.1), 671) - 0.5) + 26 * (s.noise(float2(px.y / 15, stroke * 5.7), 672) - 0.5);
    float fade = ease(0.8, 0.6, in.uv.y) * min(flash, 1.0);
    c += rgb(0x9FAAFF) * exp(-abs(way) / 16) * fade * 0.6;
    bolt = exp(-sq(way / 1.1)) * fade;
  }

  c = dimmed(c);
  if (open > 0) c = disc(s, w, c, open * (1 - 0.85 * cover));
  c += rgb(0xC9DDF0) * rainfall(s, w) * mix(0.55, 0.8, ease(-8, 5, w.elevation));
  c += rgb(0xEAF2FA) * snowfall(s, w) * mix(0.7, 1, ease(-8, 5, w.elevation));
  c += rgb(0xE8EBFF) * bolt * 0.8;
  /* A touch of grain, so smooth gradients don't band. */
  c += (hash(int(in.position.x), int(in.position.y), 999) - 0.5) * 2.4 / 255;
  return float4(c, w.opacity);
}
