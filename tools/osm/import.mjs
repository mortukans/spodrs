#!/usr/bin/env node
// Spodrs — OSM car-wash importer for Latvia.
// Usage:  node tools/osm/import.mjs            (fetch from Overpass, cache raw response)
//         node tools/osm/import.mjs --cached   (reuse tools/osm/raw-overpass.json, offline)
// No npm deps. Data © OpenStreetMap contributors, ODbL 1.0.

import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '..', '..');
const RAW_PATH = resolve(HERE, 'raw-overpass.json');
const OUT_PATH = resolve(ROOT, 'app', 'Spodrs', 'Resources', 'locations.json');

const ENDPOINTS = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
];
const USER_AGENT = 'spodrs-import/1.0';
const QUERY = `[out:json][timeout:180];
area["ISO3166-1"="LV"][admin_level=2]->.lv;
nwr["amenity"="car_wash"](area.lv);
out center tags;`;

const BBOX = { minLat: 55.6, maxLat: 58.1, minLon: 20.9, maxLon: 28.3 };
const MERGE_RADIUS_M = 50;
const MERGE_SIMILARITY = 0.6;

// ---------------------------------------------------------------- fetch

async function fetchOverpass() {
  let lastErr;
  for (let attempt = 1; attempt <= 3; attempt++) for (const url of ENDPOINTS) {
    try {
      if (attempt > 1) await new Promise((r) => setTimeout(r, 15_000 * (attempt - 1)));
      console.error(`Querying ${url} (attempt ${attempt}) …`);
      const res = await fetch(url, {
        method: 'POST',
        headers: { 'User-Agent': USER_AGENT, 'Content-Type': 'application/x-www-form-urlencoded', Accept: 'application/json' },
        body: 'data=' + encodeURIComponent(QUERY),
        signal: AbortSignal.timeout(200_000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status} ${res.statusText}`);
      const text = await res.text();
      if (!text.trimStart().startsWith("{")) throw new Error(`Non-JSON response: ${text.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").slice(0, 200)}`);
      const json = JSON.parse(text);
      if (!Array.isArray(json.elements)) throw new Error('No elements array in response');
      if (json.remark && json.elements.length === 0) throw new Error(`Overpass remark: ${json.remark}`);
      await writeFile(RAW_PATH, text);
      console.error(`Cached raw response → ${RAW_PATH}`);
      return json;
    } catch (e) {
      console.error(`  failed: ${e.message}`);
      lastErr = e;
    }
  }
  throw lastErr;
}

// ---------------------------------------------------------------- helpers

// Stable UUID v5 (SHA-1, RFC 4122) of "https://www.openstreetmap.org/<type>/<id>" in the URL namespace.
const NS_URL = '6ba7b811-9dad-11d1-80b4-00c04fd430c8';
function uuidV5(name, ns = NS_URL) {
  const nsBytes = Buffer.from(ns.replace(/-/g, ''), 'hex');
  const h = createHash('sha1').update(nsBytes).update(Buffer.from(name, 'utf8')).digest();
  const b = Buffer.from(h.subarray(0, 16));
  b[6] = (b[6] & 0x0f) | 0x50;
  b[8] = (b[8] & 0x3f) | 0x80;
  const x = b.toString('hex');
  return `${x.slice(0, 8)}-${x.slice(8, 12)}-${x.slice(12, 16)}-${x.slice(16, 20)}-${x.slice(20)}`;
}

function haversineM(aLat, aLon, bLat, bLon) {
  const R = 6371000, r = Math.PI / 180;
  const dLat = (bLat - aLat) * r, dLon = (bLon - aLon) * r;
  const s = Math.sin(dLat / 2) ** 2 + Math.cos(aLat * r) * Math.cos(bLat * r) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(s));
}

const stripDiacritics = (s) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const norm = (s) => stripDiacritics(String(s ?? '').toLowerCase()).replace(/[^a-z0-9]+/g, ' ').trim();
const yes = (v) => v != null && /^(yes|true|1)$/i.test(String(v).trim());
const no = (v) => v != null && /^(no|false|0)$/i.test(String(v).trim());

function bigrams(s) {
  const t = norm(s).replace(/ /g, '');
  const out = [];
  for (let i = 0; i < t.length - 1; i++) out.push(t.slice(i, i + 2));
  return out;
}
function dice(a, b) {
  const A = bigrams(a), B = bigrams(b);
  if (!A.length && !B.length) return norm(a) === norm(b) ? 1 : 0;
  if (!A.length || !B.length) return 0;
  const counts = new Map();
  for (const g of A) counts.set(g, (counts.get(g) ?? 0) + 1);
  let inter = 0;
  for (const g of B) { const c = counts.get(g); if (c) { inter++; counts.set(g, c - 1); } }
  return (2 * inter) / (A.length + B.length);
}

// ---------------------------------------------------------------- towns (nearest-town fallback for city)

const TOWNS = [
  ['Rīga', 56.9496, 24.1052], ['Daugavpils', 55.8747, 26.5362], ['Liepāja', 56.5047, 21.0108],
  ['Jelgava', 56.6511, 23.7214], ['Jūrmala', 56.968, 23.7704], ['Ventspils', 57.3894, 21.5606],
  ['Rēzekne', 56.5099, 27.3332], ['Valmiera', 57.5385, 25.4264], ['Jēkabpils', 56.4991, 25.8574],
  ['Ogre', 56.8162, 24.6045], ['Tukums', 56.9669, 23.1553], ['Salaspils', 56.8614, 24.35],
  ['Cēsis', 57.3119, 25.2706], ['Kuldīga', 56.9677, 21.9686], ['Olaine', 56.7853, 23.9386],
  ['Saldus', 56.6636, 22.4881], ['Talsi', 57.2447, 22.5889], ['Dobele', 56.6258, 23.2797],
  ['Sigulda', 57.1514, 24.8597], ['Bauska', 56.4079, 24.1934], ['Krāslava', 55.8951, 27.1683],
  ['Ludza', 56.5463, 27.7193], ['Madona', 56.8539, 26.2172], ['Gulbene', 57.1772, 26.7527],
  ['Alūksne', 57.4228, 27.0472], ['Limbaži', 57.5133, 24.7136], ['Aizkraukle', 56.6047, 25.2553],
  ['Balvi', 57.1314, 27.2658], ['Preiļi', 56.2942, 26.7246], ['Smiltene', 57.4244, 25.9017],
  ['Valka', 57.7752, 26.0181], ['Līvāni', 56.3539, 26.1756], ['Ādaži', 57.0753, 24.3247],
  ['Mārupe', 56.9067, 24.05], ['Ķekava', 56.8283, 24.2333], ['Saulkrasti', 57.2636, 24.4153],
  ['Lielvārde', 56.7203, 24.8114], ['Kandava', 57.0333, 22.7833], ['Aizpute', 56.7214, 21.6016],
  ['Grobiņa', 56.5394, 21.1658], ['Iecava', 56.5978, 24.2075], ['Vecumnieki', 56.6061, 24.5222],
  ['Ikšķile', 56.8339, 24.4967], ['Carnikava', 57.1306, 24.2833], ['Baloži', 56.8764, 24.1186],
  ['Kārsava', 56.7842, 27.6886], ['Viļāni', 56.5528, 26.9256], ['Auce', 56.4597, 22.9036],
  ['Skrunda', 56.6767, 22.0156], ['Rūjiena', 57.8972, 25.3297], ['Mazsalaca', 57.8622, 25.0547],
  ['Ilūkste', 55.9783, 26.2958], ['Vangaži', 57.0942, 24.5497], ['Pļaviņas', 56.6175, 25.7253],
];
function nearestTown(lat, lon) {
  let best = TOWNS[0], bd = Infinity;
  for (const t of TOWNS) { const d = haversineM(lat, lon, t[1], t[2]); if (d < bd) { bd = d; best = t; } }
  return best[0];
}

// ---------------------------------------------------------------- opening_hours

const DAY_IDX = { mo: 1, tu: 2, we: 3, th: 4, fr: 5, sa: 6, su: 7 };
const DAY_RE = '(?:mo|tu|we|th|fr|sa|su)';

function expandDays(sel) {
  const out = new Set();
  for (const part of sel.split(',')) {
    const p = part.trim();
    if (!p) continue;
    const m = p.match(new RegExp(`^(${DAY_RE})(?:\\s*-\\s*(${DAY_RE}))?$`));
    if (!m) return null;
    const a = DAY_IDX[m[1]], b = m[2] ? DAY_IDX[m[2]] : a;
    for (let d = a, n = 0; n < 7; d = (d % 7) + 1, n++) { out.add(d); if (d === b) break; }
  }
  return [...out];
}
const pad = (t) => { const [h, m] = t.split(':'); return `${h.padStart(2, '0')}:${m}`; };

/** Returns {days, alwaysOpen, unknown}. */
function parseHours(raw) {
  const empty = () => Object.fromEntries([1, 2, 3, 4, 5, 6, 7].map((d) => [String(d), []]));
  if (!raw || !String(raw).trim()) return { days: empty(), alwaysOpen: false, unknown: true };
  let s = String(raw).trim().toLowerCase().replace(/\s+/g, ' ').replace(/[–—]/g, '-').replace(/\./g, ':');
  if (s === '24/7' || s === '24/7 open' || s === 'mo-su 00:00-24:00' || s === '00:00-24:00') {
    return { days: Object.fromEntries([1, 2, 3, 4, 5, 6, 7].map((d) => [String(d), [{ open: '00:00', close: '24:00' }]])), alwaysOpen: true, unknown: false };
  }
  // A comma between a time and a day name starts a new rule ("Mo-Fr 08:00-20:00, Sa 09:00-18:00").
  s = s.replace(new RegExp(`(\\d)\\s*,\\s*(?=${DAY_RE}\\b|ph\\b)`, 'g'), '$1;');
  const days = empty();
  let any = false;
  for (let rule of s.split(';')) {
    rule = rule.trim();
    if (!rule) continue;
    if (/^ph\b/.test(rule)) continue;                       // public holidays: ignored
    rule = rule.replace(/,\s*ph\b/, '');                     // "Mo-Fr,PH 08:00-…" → drop PH
    const m = rule.match(new RegExp(`^(${DAY_RE}(?:\\s*[-,]\\s*${DAY_RE})*)?\\s*:?\\s*(.*)$`));
    if (!m) return { days: empty(), alwaysOpen: false, unknown: true };
    const dayList = m[1] ? expandDays(m[1].replace(/\s+/g, '')) : [1, 2, 3, 4, 5, 6, 7];
    if (!dayList) return { days: empty(), alwaysOpen: false, unknown: true };
    const body = m[2].trim();
    let intervals;
    if (body === 'off' || body === 'closed') intervals = [];
    else if (body === '24/7') intervals = [{ open: '00:00', close: '24:00' }];
    else {
      intervals = [];
      for (const span of body.split(',')) {
        const t = span.trim().match(/^(\d{1,2}:\d{2})\s*-\s*(\d{1,2}:\d{2})\+?$/);
        if (!t) return { days: empty(), alwaysOpen: false, unknown: true };
        intervals.push({ open: pad(t[1]), close: pad(t[2]) });
      }
    }
    for (const d of dayList) days[String(d)] = intervals;     // later rules override earlier ones
    any = true;
  }
  if (!any) return { days: empty(), alwaysOpen: false, unknown: true };
  const alwaysOpen = Object.values(days).every((iv) => iv.length === 1 && iv[0].open === '00:00' && iv[0].close === '24:00');
  return { days, alwaysOpen, unknown: false };
}

// ---------------------------------------------------------------- tag mapping

const KNOWN_BRANDS = ['circle k', 'neste', 'virsi', 'viada', 'kool', 'astarte', 'lukoil', 'gotika', 'latvijas nafta', 'orlen', 'statoil', 'amic', 'lateko', 'mamas d', 'gotika auto'];
const isKnownBrand = (s) => { const n = norm(s); return !!n && KNOWN_BRANDS.some((b) => n.includes(b)); };

function inferOffers(t) {
  const name = norm(`${t.name ?? ''} ${t['name:lv'] ?? ''}`);
  const brand = norm(`${t.brand ?? ''} ${t.operator ?? ''}`);
  const cw = norm(t.car_wash ?? t['car_wash:type'] ?? '');
  const covered = yes(t.covered) || yes(t.indoor) || t.covered === 'roof';
  const offers = [];
  const add = (type, indoor) => { if (!offers.some((o) => o.type === type && o.indoor === indoor)) offers.push({ type, indoor }); };
  const selfService = yes(t.self_service) || cw.includes('self') || /pasapkalpos|self service|selfservice/.test(name);
  const automated = yes(t.automated) || cw.includes('automat') || cw.includes('portal') || /automat|portal/.test(name);

  if (cw.includes('tunnel') || /tunel|tunnel/.test(name)) add('tunnel', true);
  if (yes(t.touchless) || yes(t.brushless) || cw.includes('touchless') || /bezkontakt|touchless|brushless/.test(name)) add('touchless', true);
  if (automated) add('portal', true);
  if (selfService) add('self_service', covered);
  if ((no(t.self_service) && !automated) || /roku mazg|hand wash|handwash/.test(name) || cw.includes('hand')) add('hand', true);
  if (/detail/.test(name) || /detail/.test(brand)) add('detailing', true);
  if (/mobil.*mazg|mobile wash/.test(name)) add('mobile', false);

  if (offers.length === 0 && (isKnownBrand(t.brand) || isKnownBrand(t.operator) || isKnownBrand(t.name))) {
    add('portal', true);
    return { offers, guessed: false, brandInferred: true };
  }
  if (offers.length === 0) return { offers: [{ type: 'portal', indoor: true }], guessed: true, brandInferred: false };
  return { offers, guessed: false, brandInferred: false };
}

function inferPayments(t) {
  const p = new Set();
  if (['payment:cards', 'payment:credit_cards', 'payment:debit_cards', 'payment:visa', 'payment:mastercard', 'payment:maestro', 'payment:contactless'].some((k) => yes(t[k]))) p.add('card');
  if (yes(t['payment:cash'])) p.add('cash');
  if (yes(t['payment:coins'])) p.add('coins');
  if (yes(t['payment:mobilly'])) p.add('mobilly');
  return [...p];
}
function inferServices(t) {
  const s = new Set();
  if (yes(t.vacuum) || yes(t.vacuum_cleaner) || yes(t['car_wash:vacuum'])) s.add('vacuum');
  if (yes(t['car_wash:underbody']) || yes(t.underbody)) s.add('underbody');
  if (yes(t.wax) || yes(t['car_wash:wax'])) s.add('wax');
  if (yes(t['car_wash:interior']) || yes(t.interior)) s.add('interior');
  return [...s];
}
function parseHeight(v) {
  if (!v) return null;
  const s = String(v).trim();
  const ft = s.match(/^(\d+)'\s*(?:(\d+)")?$/);
  if (ft) return Math.round((+ft[1] * 0.3048 + (+(ft[2] ?? 0)) * 0.0254) * 100) / 100;
  const m = s.replace(',', '.').match(/^(\d+(?:\.\d+)?)\s*(m)?$/i);
  if (!m) return null;
  const h = +m[1];
  return h > 0 && h < 10 ? Math.round(h * 100) / 100 : null;
}
function normWebsite(v) {
  if (!v) return null;
  let s = String(v).trim().split(/[;\s]+/)[0];
  if (!s) return null;
  if (!/^https?:\/\//i.test(s)) s = 'https://' + s.replace(/^\/+/, '');
  return s;
}
function normPhone(v) {
  if (!v) return null;
  return String(v).split(';')[0].trim() || null;
}

function mapElement(el) {
  const t = el.tags ?? {};
  const lat = el.lat ?? el.center?.lat;
  const lon = el.lon ?? el.center?.lon;
  if (lat == null || lon == null) return null;
  const brandName = (t.brand ?? t.operator ?? '').trim() || null;
  const name = (t.name ?? t['name:lv'] ?? '').trim() || (t.brand ? `${t.brand.trim()} mazgātava` : 'Automazgātava');
  const city = (t['addr:city'] ?? '').trim() || nearestTown(lat, lon);
  const street = [t['addr:street'] ?? t['addr:place'], t['addr:housenumber']].filter(Boolean).join(' ').trim();
  const { offers, guessed, brandInferred } = inferOffers(t);
  const h = parseHours(t.opening_hours);
  const ref = `${el.type}/${el.id}`;
  return {
    id: uuidV5(`https://www.openstreetmap.org/${ref}`),
    name,
    brandId: null,
    brandName,
    offers,
    guessed,
    ...(brandInferred ? { offersFromBrand: true } : {}),
    address: street || city,
    city,
    latitude: Math.round(lat * 1e7) / 1e7,
    longitude: Math.round(lon * 1e7) / 1e7,
    hours: { days: h.days, alwaysOpen: h.alwaysOpen },
    ...(h.unknown ? { hoursUnknown: true } : {}),
    payments: inferPayments(t),
    services: inferServices(t),
    maxHeightM: parseHeight(t.maxheight ?? t['maxheight:physical']),
    photoPath: null,
    phone: normPhone(t.phone ?? t['contact:phone']),
    website: normWebsite(t.website ?? t['contact:website'] ?? t.url),
    source: 'osm',
    sourceRef: ref,
    verified: false,
    verifiedAt: null,
    distanceM: null,
    cellId: `${Math.floor(lat / 0.1)}_${Math.floor(lon / 0.15)}`,
    _tagCount: Object.keys(t).length,
    _rawOpening: t.opening_hours ?? null,
  };
}

// ---------------------------------------------------------------- merge

function mergeInto(keep, other) {
  const offers = [...keep.offers];
  // A guessed placeholder is dropped as soon as real offer data exists on either side.
  const realOther = other.guessed ? [] : other.offers;
  for (const o of realOther) if (!offers.some((x) => x.type === o.type && x.indoor === o.indoor)) offers.push(o);
  keep.offers = keep.guessed && realOther.length ? realOther.slice() : offers;
  keep.guessed = keep.guessed && other.guessed;
  if (!keep.guessed) delete keep.offersFromBrand;
  if (!keep.guessed && keep.offers.length && other.offersFromBrand && keep.offersFromBrand) keep.offersFromBrand = true;
  keep.payments = [...new Set([...keep.payments, ...other.payments])];
  keep.services = [...new Set([...keep.services, ...other.services])];
  if (keep.hoursUnknown && !other.hoursUnknown) { keep.hours = other.hours; delete keep.hoursUnknown; }
  for (const k of ['brandName', 'phone', 'website', 'maxHeightM']) if (keep[k] == null && other[k] != null) keep[k] = other[k];
  if (keep.address === keep.city && other.address !== other.city) keep.address = other.address;
  keep.mergedRefs = [...(keep.mergedRefs ?? []), other.sourceRef, ...(other.mergedRefs ?? [])];
}

function dedupe(list) {
  // Sort by tag count desc so the richer entry is always the survivor.
  const items = [...list].sort((a, b) => b._tagCount - a._tagCount);
  const alive = new Array(items.length).fill(true);
  let merged = 0;
  for (let i = 0; i < items.length; i++) {
    if (!alive[i]) continue;
    for (let j = i + 1; j < items.length; j++) {
      if (!alive[j]) continue;
      const a = items[i], b = items[j];
      if (Math.abs(a.latitude - b.latitude) > 0.001) continue; // ~110 m prefilter
      if (haversineM(a.latitude, a.longitude, b.latitude, b.longitude) > MERGE_RADIUS_M) continue;
      if (dice(a.name, b.name) < MERGE_SIMILARITY) continue;
      mergeInto(a, b);
      alive[j] = false;
      merged++;
    }
  }
  return { list: items.filter((_, i) => alive[i]), merged };
}

// ---------------------------------------------------------------- main

async function main() {
  const cached = process.argv.includes('--cached');
  const raw = cached ? JSON.parse(await readFile(RAW_PATH, 'utf8')) : await fetchOverpass();
  const elements = raw.elements ?? [];
  console.error(`Overpass elements: ${elements.length}${raw.osm3s?.timestamp_osm_base ? ` (OSM base ${raw.osm3s.timestamp_osm_base})` : ''}`);

  let mapped = elements.map(mapElement).filter(Boolean);
  const before = mapped.length;
  mapped = mapped.filter((l) => l.latitude >= BBOX.minLat && l.latitude <= BBOX.maxLat && l.longitude >= BBOX.minLon && l.longitude <= BBOX.maxLon);
  const outside = before - mapped.length;

  const { list, merged } = dedupe(mapped);
  const coll = new Intl.Collator('lv');
  list.sort((a, b) => coll.compare(a.city, b.city) || coll.compare(a.name, b.name) || a.sourceRef.localeCompare(b.sourceRef));

  const unparsed = [];
  for (const l of list) {
    if (l.hoursUnknown && l._rawOpening) unparsed.push(l._rawOpening);
    delete l._tagCount; delete l._rawOpening;
  }

  await mkdir(dirname(OUT_PATH), { recursive: true });
  await writeFile(OUT_PATH, '[\n' + list.map((l) => JSON.stringify(l)).join(',\n') + '\n]\n');

  // ---- summary
  const perCity = new Map();
  for (const l of list) perCity.set(l.city, (perCity.get(l.city) ?? 0) + 1);
  const top = [...perCity].sort((a, b) => b[1] - a[1]).slice(0, 15);
  const parsedHours = list.filter((l) => !l.hoursUnknown).length;
  const typeCounts = {};
  for (const l of list) for (const o of l.offers) if (!l.guessed) typeCounts[o.type] = (typeCounts[o.type] ?? 0) + 1;

  console.log(`\nWrote ${OUT_PATH}`);
  console.log(`Total locations:        ${list.length}  (raw ${elements.length}, outside bbox ${outside}, merged duplicates ${merged})`);
  console.log(`Parsed opening hours:   ${parsedHours}  (24/7: ${list.filter((l) => l.hours.alwaysOpen).length}, tag present but unparseable: ${unparsed.length})`);
  console.log(`Guessed offers:         ${list.filter((l) => l.guessed).length}  (+ ${list.filter((l) => l.offersFromBrand).length} inferred from fuel brand only)`);
  console.log(`Offer types (non-guessed): ${JSON.stringify(typeCounts)}`);
  console.log(`With payments: ${list.filter((l) => l.payments.length).length}, services: ${list.filter((l) => l.services.length).length}, website: ${list.filter((l) => l.website).length}, phone: ${list.filter((l) => l.phone).length}`);
  console.log('Top cities:');
  for (const [c, n] of top) console.log(`  ${c.padEnd(14)} ${n}`);
  if (unparsed.length) console.log(`Unparseable opening_hours samples: ${JSON.stringify([...new Set(unparsed)].slice(0, 10))}`);
}

main().catch((e) => { console.error(e); process.exit(1); });
