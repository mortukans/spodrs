// Spodrs — wash index engine (pure functions, no I/O).
// Runs in a Supabase Edge Function (Deno) or Node 22+ (--experimental-strip-types).
// Spec: docs/Spodrs-Design-Document.md §5. Test cases: code/tests/index-fixtures.json.
// Written as a reference implementation; it was executed against the fixtures in this package.

export type Hour = {
  time: string;              // ISO local time, Europe/Riga, e.g. "2026-04-18T09:00"
  temp: number;              // °C at 2 m
  precipProb: number;        // 0–100, precipitation_probability
  precipMm: number;          // precipitation (mm) in that hour
  snowfallCm: number;        // snowfall (cm) in that hour
  weatherCode: number;       // WMO code (Open-Meteo weather_code)
  gust: number;              // m/s, wind_gusts_10m
  cloud: number;             // 0–100, cloud_cover
  pollen: number;            // max of alder/birch/grass grains per m³ (0 if unknown)
};

export type FactorId = "rain24" | "rain48" | "snow" | "salt" | "dayRain" | "frost" | "wind" | "pollen" | "heat";
export type Penalty = { id: FactorId; value: number; detail: string };
export type HourIndex = { time: string; index: number; penalties: Penalty[] };
export type Tier = "excellent" | "good" | "mid" | "poor";
export type DayResult = {
  date: string; index: number; tier: Tier;
  bestWindow: { start: string; end: string };   // end is exclusive (start of the first hour after the window)
  penalties: Penalty[];                          // penalties of the best hour
  reasonKeys: string[];                          // 1–2 localisation keys, joined with " · " in the UI (see reasonKeys())
  saltyRoads: boolean; rainingNow: boolean; tempAtBest: number;
};

export const RULES = {
  rain24Factor: 0.45, rain48Factor: 0.2, snowPenalty: 30, saltPenalty: 15, dayRainPenalty: 15,
  frostMild: 10, frostHard: 20, windPenalty: 10, windGustLimit: 10, pollenPenalty: 10, pollenHigh: 100,
  heatPenalty: 5, heatTemp: 25, heatMaxCloud: 30,
  saltTempMin: -5, saltTempMax: 3, wetMm: 0.1,
  windowFirstHour: 9, windowLastHour: 18, bestWindowTolerance: 5,
  snowCodes: [56, 57, 66, 67, 71, 73, 75, 77, 85, 86],
  outdoorSelfServiceMinTemp: 2,
} as const;

// Round half up: 4.5 -> 5, 4.05 -> 4. Every penalty is rounded on its own, before summing.
const r = (x: number) => Math.floor(x + 0.5);
const clamp = (x: number) => Math.max(1, Math.min(100, x));
export const tierOf = (i: number): Tier => (i >= 80 ? "excellent" : i >= 60 ? "good" : i >= 40 ? "mid" : "poor");

/** hours: continuous hourly series covering [h-72, h+48] for every h of the day being scored. */
export function scoreHour(hours: Hour[], h: number): HourIndex {
  const at = hours[h];
  const slice = (a: number, b: number) => hours.slice(Math.max(0, h + a), Math.min(hours.length, h + b));
  const next24 = slice(1, 25), next24to48 = slice(25, 49), next48 = slice(1, 49), past72 = slice(-72, 1);
  const dayStart = h - (hourOf(at.time) - RULES.windowFirstHour);
  const washDay = hours.slice(dayStart, dayStart + (RULES.windowLastHour - RULES.windowFirstHour + 1));
  const max = (xs: Hour[], f: (x: Hour) => number) => xs.reduce((m, x) => Math.max(m, f(x)), 0);
  const p: Penalty[] = [];
  const add = (id: FactorId, value: number, detail: string) => { if (value > 0) p.push({ id, value, detail }); };

  const p24 = max(next24, x => x.precipProb);
  add("rain24", r(p24 * RULES.rain24Factor), `${p24}%`);
  const p48 = max(next24to48, x => x.precipProb);
  add("rain48", r(p48 * RULES.rain48Factor), `${p48}%`);
  const snow = next48.some(x => x.snowfallCm > 0 || (RULES.snowCodes as readonly number[]).includes(x.weatherCode));
  add("snow", snow ? RULES.snowPenalty : 0, "");
  const salt = past72.some(x => x.temp >= RULES.saltTempMin && x.temp <= RULES.saltTempMax && x.precipMm >= RULES.wetMm);
  add("salt", salt ? RULES.saltPenalty : 0, "");
  const dayRain = washDay.some(x => x.precipMm >= RULES.wetMm);
  add("dayRain", dayRain ? RULES.dayRainPenalty : 0, "");
  add("frost", at.temp < -10 ? RULES.frostHard : at.temp < 0 ? RULES.frostMild : 0, `${at.temp}`);
  const gust = max(next24, x => x.gust);
  add("wind", gust > RULES.windGustLimit ? RULES.windPenalty : 0, `${gust}`);
  const pol = max(next24, x => x.pollen);
  add("pollen", pol >= RULES.pollenHigh ? RULES.pollenPenalty : 0, `${pol}`);
  add("heat", at.temp > RULES.heatTemp && at.cloud < RULES.heatMaxCloud ? RULES.heatPenalty : 0, "");

  return { time: at.time, index: clamp(100 - p.reduce((s, x) => s + x.value, 0)), penalties: p };
}

export const hourOf = (iso: string) => Number(iso.slice(11, 13));

/** Scores one calendar day: every start hour 09:00–18:00, day index = best hour. */
export function scoreDay(hours: Hour[], date: string, nowIndex?: number): DayResult {
  const idx: number[] = [];
  hours.forEach((x, i) => { if (x.time.startsWith(date) && hourOf(x.time) >= RULES.windowFirstHour && hourOf(x.time) <= RULES.windowLastHour) idx.push(i); });
  const scored = idx.map(i => scoreHour(hours, i));
  const best = scored.reduce((b, x) => (x.index > b.index ? x : b), scored[0]);
  // Best window: the first contiguous run that contains the best hour, all hours >= best - tolerance.
  const bi = scored.indexOf(best);
  let a = bi, z = bi;
  while (a > 0 && scored[a - 1].index >= best.index - RULES.bestWindowTolerance) a--;
  while (z < scored.length - 1 && scored[z + 1].index >= best.index - RULES.bestWindowTolerance) z++;
  const endHour = hourOf(scored[z].time) + 1;
  const tier = tierOf(best.index);
  const bestHour = hours[idx[bi]];
  return {
    date, index: best.index, tier,
    bestWindow: { start: scored[a].time.slice(11, 16), end: `${String(endHour).padStart(2, "0")}:00` },
    penalties: best.penalties,
    reasonKeys: reasonKeys(best.penalties, tier, nowIndex !== undefined && hours[nowIndex].precipMm >= RULES.wetMm),
    saltyRoads: best.penalties.some(x => x.id === "salt"),
    rainingNow: nowIndex !== undefined && hours[nowIndex].precipMm >= RULES.wetMm,
    tempAtBest: bestHour.temp,
  };
}

// Reason line = up to two parts joined by " · ":
//  1) "reason.rainingNow" if it rains right now; else "reason.dry48" on excellent days or with no penalties;
//     else the biggest penalty (ties: table order).
//  2) the biggest NON-precipitation penalty (salt, frost, wind, pollen, heat) that is >= 10 and not already part 1.
//  The app appends the temperature ("· +14 °C") when only one part exists and the tier is excellent or good.
const ORDER: FactorId[] = ["rain24", "rain48", "snow", "salt", "dayRain", "frost", "wind", "pollen", "heat"];
const PRECIP: FactorId[] = ["rain24", "rain48", "snow", "dayRain"];
export function reasonKeys(p: Penalty[], tier: Tier, rainingNow = false): string[] {
  const sorted = [...p].sort((x, y) => y.value - x.value || ORDER.indexOf(x.id) - ORDER.indexOf(y.id));
  let first: string;
  if (rainingNow) first = "reason.rainingNow";
  else if (tier === "excellent" || p.length === 0) return ["reason.dry48"];
  else first = `reason.${sorted[0].id}`;
  const second = sorted.find(x => !PRECIP.includes(x.id) && x.value >= 10 && `reason.${x.id}` !== first);
  return second ? [first, `reason.${second.id}`] : [first];
}

// ---------- recommendation ----------
export type WashType = "tunnel" | "portal" | "touchless" | "selfService" | "hand" | "detailing" | "mobile";
export type Offer = { type: WashType; indoor: boolean };
export type Advice = { allowed: (o: Offer) => boolean; addUnderbody: boolean; recommendWash: boolean };

export function advise(day: DayResult): Advice {
  const indoorOnly = day.tier === "mid" || day.tier === "poor" || day.rainingNow;
  const cold = day.tempAtBest < RULES.outdoorSelfServiceMinTemp;
  return {
    recommendWash: day.tier !== "poor",
    addUnderbody: day.saltyRoads,
    allowed: (o) => {
      if (o.type === "mobile") return !indoorOnly && !cold;           // happens outdoors at the customer
      if (!o.indoor && indoorOnly) return false;
      if (!o.indoor && o.type === "selfService" && cold) return false; // hard rule: no outdoor bays in the cold
      return true;
    },
  };
}
// For tier "poor": recommendWash=false, but allowed() still answers the "Ja tomēr vajag" fallback (indoor only).
