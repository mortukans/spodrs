"""Owner-checked location list (Spodrs-Latvia-Checked.xlsx, 20 Dec 2026) -> app/Spodrs/Resources/locations.json.

Run:  python -I tools/xlsx/import.py <path/to/Spodrs-Latvia-Checked.xlsx>

Sheets used: Staging (app-format records, one per location), Offers (one row per wash offer with its own
indoor flag), Locations (Locality, Notes, Revision for holds). Rules:
- Skip inactive records and Revision = Hold (closure review: LV065, LV174).
- Offers come from the Offers sheet (fallback: Staging.offers). indoor blank -> default by type:
  self_service / mobile outdoor, every other type indoor (spec §5.5 needs a value).
- No offer known: fuel-station automatic wash ("Automatic wash" in Notes, or a station brand) -> portal indoor;
  anything else -> portal indoor marked guessed. Both carry `guessed: true`.
- Blank hours -> hoursUnknown. Blank name -> "Automazgātava". Blank city -> Locality without the ≈ prefix.
- Unknown payment/service values are dropped (the app's enums are fixed).
"""
import json, sys, re
from pathlib import Path
import openpyxl

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "app/Spodrs/Resources/locations.json"
PAYMENTS = {"card", "cash", "coins", "mobilly", "circle_k_app", "neste_app"}
SERVICES = {"vacuum", "underbody", "wax", "interior", "vans"}
TYPES = {"tunnel", "portal", "touchless", "self_service", "hand", "detailing", "mobile"}
STATION_BRANDS = {"Circle K", "VIADA", "Virši", "Neste", "Neste Easy Wash", "Kool", "Astarte Nafta"}

def table(wb, name):
    rows = list(wb[name].iter_rows(values_only=True))
    head = rows[0]
    return [dict(zip(head, r)) for r in rows[1:] if any(v is not None for v in r)]

def js(v, default):
    if v in (None, ""): return default
    try: return json.loads(v)
    except Exception: return default

# Facts from a network's own site that the sheet lacks (checked 2026-12-21).
BRAND_EXTRA = {
    "PRO BRO": {"services": ["underbody"]},   # probroexpress.com: VIP programme has underbody anti-corrosion
}

def blank(v): return v is None or str(v).strip() in ("", "—", "-")

def main(path):
    wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
    staging, offers, locs = table(wb, "Staging"), table(wb, "Offers"), table(wb, "Locations")
    by_code = {l["Code"]: l for l in locs}
    offers_by_id = {}
    for o in offers:
        t = (o.get("type") or "").strip()
        if t not in TYPES: continue
        indoor = o.get("indoor")
        offers_by_id.setdefault(o["location_id"], []).append((t, indoor if isinstance(indoor, bool) else None))

    out, skipped, stats = [], [], {"guessed": 0, "hoursUnknown": 0, "fromOffers": 0}
    for s in staging:
        loc = by_code.get(s["Code"], {})
        if s.get("active") is False or (loc.get("Revision") or "") == "Hold":
            skipped.append(s["Code"]); continue
        raw = offers_by_id.get(s["id"]) or [(o.get("type"), o.get("indoor")) for o in js(s.get("offers"), []) if o.get("type") in TYPES]
        guessed = False
        if raw: stats["fromOffers"] += 1
        else:
            guessed = True
            raw = [("portal", True)]
        seen, offs = set(), []
        for t, indoor in raw:
            if indoor is None: indoor = t not in ("self_service", "mobile")
            key = (t, indoor)
            if key in seen: continue
            seen.add(key); offs.append({"type": t, "indoor": bool(indoor)})
        if guessed: stats["guessed"] += 1

        hours = js(s.get("hours"), None)
        hours_unknown = hours is None
        if hours_unknown:
            hours = {"always_open": False, "days": {}}; stats["hoursUnknown"] += 1
        days = {str(d): [] for d in range(1, 8)}
        for d, iv in (hours.get("days") or {}).items():
            days[str(d)] = [{"open": i["open"], "close": i["close"]} for i in iv]

        city = s.get("city") or re.sub(r"^≈\s*", "", loc.get("Locality") or "") or "Latvija"
        name = s.get("name") if not blank(s.get("name")) else "Automazgātava"
        site = s.get("website") or (s.get("source_ref") if str(s.get("source_ref") or "").startswith("http") else None)
        lat, lon = float(s["latitude"]), float(s["longitude"])
        rec = {
            "id": s["id"], "name": name,
            "brandId": s.get("brand_id"), "brandName": s.get("brand_name"),
            "offers": offs,
            "address": s.get("address") or city, "city": city,
            "latitude": lat, "longitude": lon,
            "hours": {"days": days, "alwaysOpen": bool(hours.get("always_open"))},
            "payments": [p for p in js(s.get("payments"), []) if p in PAYMENTS],
            "services": sorted({x for x in js(s.get("services"), []) if x in SERVICES}),
            "maxHeightM": float(s["max_height_m"]) if s.get("max_height_m") not in (None, "") else None,
            "photoPath": None, "phone": s.get("phone"), "website": site,
            "source": {"brand_site": "brand_site", "osm": "osm", "google": "google"}.get(s.get("source"), "manual"),
            "sourceRef": s.get("source_ref"), "verified": False, "verifiedAt": None, "distanceM": None,
            "cellId": s.get("cell_id") or f"{int(lat // 0.1)}_{int(lon // 0.15)}",
            "code": s["Code"],
        }
        extra = BRAND_EXTRA.get(rec.get("brandName") or "")
        if extra:
            rec["services"] = sorted(set(rec["services"]) | set(extra["services"]))
        if hours_unknown: rec["hoursUnknown"] = True
        if guessed: rec["guessed"] = True
        out.append(rec)

    out.sort(key=lambda r: (r["city"], r["name"]))
    OUT.write_text("[\n" + ",\n".join(json.dumps(r, ensure_ascii=False) for r in out) + "\n]\n", encoding="utf-8")
    from collections import Counter
    print(f"written {len(out)} -> {OUT}; skipped {skipped}")
    print(stats)
    print("types:", Counter(o["type"] for r in out for o in r["offers"]).most_common())
    print("cities:", Counter(r["city"] for r in out).most_common(10))
    print("sources:", Counter(r["source"] for r in out).most_common())

if __name__ == "__main__":
    main(sys.argv[1])
