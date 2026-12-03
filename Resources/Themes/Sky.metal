// The sky behind the whole dashboard (Sources/EdgeCore/SkyBackdrop.swift). It continues Weather.metal,
// whose rain, snow and lightning it uses: both are compiled as one with Live.metal.
//
// Unlike the weather widget's, it is composed for the full width of the Edge and has the colours of a
// real sky. `toned` then makes it dark enough for a dark theme's cards; SkyBackdropTests checks the
// contrast on every theme's.

/// Matches `LiveRenderer.BackdropUniforms`; see `SkyBackdrop` for what the numbers mean.
struct Backdrop {
  float sun, moon;
  /// 1 behind a light theme's cards.
  float bright;
};

/// Holds daylight back behind dark cards, keeping its hue, and leaves the night as it is. The sun and
/// moon, `disc`, stay brighter than what is around them.
static float3 toned(float3 c, float bright, float disc) {
  if (bright > 0.5) return c;
  return c * pow(1 / (1 + mix(2.5, 1.4, disc) * luminance(c)), 1 / 2.2);
}

static float3 openSky(float down, float elevation) {
  const uint night[] = {0x040713, 0x0A1126, 0x17223F};
  const uint twilight[] = {0x161F4A, 0x533C74, 0xB9604C};
  const uint low[] = {0x2C5A9A, 0x8C86AA, 0xF0A465};
  const uint day[] = {0x2A72BC, 0x549AD8, 0xA2CEEE};
  return byHour(elevation, ramp(night, down), ramp(twilight, down), ramp(low, down), ramp(day, down));
}

/// The sun's disc and the light around it, wide and warm when it is low.
static float3 sunshine(Scene s, Weather w, Backdrop b, float3 c, float clear, thread float &disc) {
  float shown = ease(-7, 0, w.elevation) * clear;
  if (shown <= 0) return c;
  float2 at = w.size * float2(0.5 + 0.44 * clamp(2 * b.sun - 1, -1.08, 1.08), mix(0.98, 0.16, saturate(w.elevation / 50)));
  float2 away = s.px - at;
  // Near the horizon the light spreads along it.
  float low = ease(14, 1, w.elevation), d = length(away), wide = length(away * float2(mix(1, 0.5, low), 1));
  float3 tint = mix(rgb(0xFFF3D2), rgb(0xFF9A4A), low);
  float rays = 0.75 + 0.5 * beams(s, away / max(d, 1.0));
  c += tint * shown * (mix(0.16, 0.30, low) * exp(-wide / 520) + 0.34 * rays * exp(-wide / 170));
  disc = ease(47, 44, d) * ease(-2, 0, w.elevation) * clear;
  return mix(c, mix(rgb(0xFFFBEC), mix(rgb(0xFFB57C), rgb(0xFFE3A0), b.bright), low), disc);
}

static float3 moonshine(Scene s, Weather w, Backdrop b, float3 c, float clear, thread float &disc) {
  float shown = ease(-4, -10, w.elevation) * clear;
  if (shown <= 0) return c;
  float aside = clamp(2 * b.moon - 1, -1.0, 1.0);
  const float radius = 40;
  float2 q = (s.px - w.size * float2(0.5 + 0.42 * aside, 0.22 + 0.42 * aside * aside)) / radius;
  float r = length(q), phase = 2 * M_PI_F * w.moon, full = 0.5 * (1 - cos(phase));
  c += rgb(0x8FA6D8) * shown * full * (0.30 * exp(-max(r - 1, 0.0) / 0.9) + 0.16 * exp(-r / 7));
  if (r > 1.1) return c;
  // Lit from the side the sun is on.
  float lit = ease(-0.06, 0.16, dot(float3(q, sqrt(max(1 - r * r, 0.0))), float3(sin(phase), 0, -cos(phase))));
  float3 face = rgb(0xE9EAF0) * (0.78 + 0.22 * ease(0.35, 0.62, s.fbm(q * 1.6 + 5, 4, 610)));
  disc = ease(1.02, 0.98, r) * shown;
  return mix(c, mix(rgb(0x141B31), face, lit), disc);
}

/// Clouds as large as they look from the ground, lit from above. `cover` is how much they hide.
static float3 overcast(Scene s, Weather w, float3 c, float flash, thread float &cover) {
  cover = 0;
  if (w.clouds <= 0) return c;
  float2 p = float2(s.px.x / 560 - s.t * (0.006 + 0.034 * w.wind), s.px.y / 270);
  float swirl = s.fbm(p * 1.3 + float2(s.t * 0.004, 0), 3, 721);
  float n = s.fbm(p + 0.7 * swirl, 6, 720), above = s.fbm(p + 0.7 * swirl - float2(0.05, 0.20), 4, 720);
  float from = mix(0.64, 0.0, sq(w.clouds));
  cover = ease(from, from + mix(0.16, 0.30, w.clouds), n);
  float3 bright = byHour(w.elevation, rgb(0x2C3550), rgb(0xB4788A), rgb(0xF6CBA6), rgb(0xF4F7FA));
  float3 dark = byHour(w.elevation, rgb(0x0E1426), rgb(0x3D385C), rgb(0x7C7692), rgb(0x98ABC0));
  // A closed sky keeps little of the sunset.
  float grey = 0.8 * ease(0.5, 1, w.clouds);
  bright = mix(bright, byHour(w.elevation, rgb(0x2C3550), rgb(0x5E627C), rgb(0xA3A6B2), rgb(0xC6D0D9)), grey);
  dark = mix(dark, byHour(w.elevation, rgb(0x0E1426), rgb(0x262A40), rgb(0x5A6174), rgb(0x8292A3)), grey);
  // Nor does it show blue or red where it is thin.
  c = mix(c, dark * mix(1, 0.6, w.gloom), ease(0.7, 0.95, w.clouds));
  float lit = saturate(0.5 + (n - above) * 3.4);
  float3 cloud = mix(dark, bright, lit) * mix(1, 0.5, w.gloom);
  cloud += rgb(0xB9C2FF) * flash * (0.25 + 0.75 * lit);
  return mix(c, cloud, cover * 0.95);
}

static float3 mist(Scene s, Weather w, float3 c) {
  if (w.fog <= 0) return c;
  float drift = s.t * (0.010 + 0.025 * w.wind);
  float far = s.fbm(float2(s.px.x / 760 - drift, s.px.y / 170 + s.t * 0.005), 4, 730);
  float near = s.fbm(float2(s.px.x / 480 + drift * 1.6, s.px.y / 110 - s.t * 0.007), 4, 731);
  float3 thin = byHour(w.elevation, rgb(0x141A2B), rgb(0x3A3850), rgb(0x78808E), rgb(0x92A0AE));
  float3 thick = byHour(w.elevation, rgb(0x3A435C), rgb(0x80738A), rgb(0xBDB6B8), rgb(0xD2DAE1));
  c = mix(c, mix(thin, thick, 0.75 * ease(0.34, 0.66, far)), 0.9 * w.fog);
  return mix(c, thick, w.fog * 0.8 * ease(0.46, 0.74, near));
}

fragment float4 sky(Pixel in [[stage_in]], constant Weather &weather [[buffer(0)]], constant Backdrop &backdrop [[buffer(1)]],
                    texture2d<float> image [[texture(0)]], texture2d<float> grid [[texture(1)]]) {
  Weather w = weather;
  Backdrop b = backdrop;
  float2 px = in.uv * w.size;
  Scene s = {image, grid, in.uv, px, px.x, px.y, w.time};

  float3 c = openSky(in.uv.y, w.elevation);
  float open = 1 - ease(0.45, 0.9, w.clouds), night = ease(-5, -14, w.elevation);
  if (night * open > 0) {
    c += (float3(0.88, 0.92, 1) * s.stars(px, 19, 0.35, 700) * 0.7 + float3(1, 0.95, 0.88) * s.stars(px, 110, 0.5, 705)) * night * open * (1 - 0.6 * in.uv.y);
  }
  float sun = 0, moon = 0;
  c = sunshine(s, w, b, c, open, sun);
  c = moonshine(s, w, b, c, open, moon);
  int stroke = 0;
  float flash = lightning(w, w.time, stroke);
  float cover = 0;
  c = overcast(s, w, c, flash * 0.5, cover);
  c = mist(s, w, c);

  float bolt = 0;
  if (flash > 0.01 && in.uv.y < 0.85) {
    float way = px.x - w.size.x * (0.1 + 0.8 * hash(stroke, 2, 670));
    way -= 190 * (s.noise(float2(px.y / 170, stroke * 3.1), 671) - 0.5) + 50 * (s.noise(float2(px.y / 32, stroke * 5.7), 672) - 0.5);
    float fade = ease(0.85, 0.6, in.uv.y) * min(flash, 1.0);
    c += rgb(0x9FAAFF) * exp(-abs(way) / 34) * fade * 0.6;
    bolt = exp(-sq(way / 1.8)) * fade;
  }

  c = toned(c, b.bright, max(sun, moon) * (1 - cover));
  // Larger than on the widget's card, as the whole dashboard is seen from further away.
  Scene drops = s;
  drops.px = px / 1.6;
  float daylight = ease(-8, 5, w.elevation);
  // White on a bright sky would vanish, so rain is darker than it there.
  float3 water = mix(rgb(0xC9DDF0), rgb(0x5F7488), b.bright * daylight);
  c = mix(c, water, saturate(rainfall(drops, w) * mix(0.55, mix(0.8, 1.5, b.bright), daylight)));
  c = mix(c, rgb(0xFBFDFF), saturate(snowfall(drops, w) * mix(0.7, mix(1.0, 1.8, b.bright), daylight)));
  c += rgb(0xE8EBFF) * bolt * 0.8;
  /* A touch of grain, so smooth gradients don't band. */
  c += (hash(int(in.position.x), int(in.position.y), 999) - 0.5) * 2.4 / 255;
  return float4(c, w.opacity);
}
