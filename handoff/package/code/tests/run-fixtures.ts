// Run: node --experimental-strip-types code/tests/run-fixtures.ts   (Node 22.6+)  or  deno run --allow-read
import { scoreDay, advise } from "../server/washIndex.ts";
import { readFileSync } from "node:fs";
const cases = JSON.parse(readFileSync(new URL("./index-fixtures.json", import.meta.url), "utf8"));
let fail = 0;
for (const c of cases) {
  const d = scoreDay(c.hours, c.date);
  const e = c.expected; const errs: string[] = [];
  if (e.index !== undefined && d.index !== e.index) errs.push(`index ${d.index} != ${e.index}`);
  if (e.tier && d.tier !== e.tier) errs.push(`tier ${d.tier} != ${e.tier}`);
  if (e.reasonKeys && d.reasonKeys.join("+") !== e.reasonKeys.join("+")) errs.push(`reason ${d.reasonKeys} != ${e.reasonKeys}`);
  if (e.bestWindow && (d.bestWindow.start !== e.bestWindow[0] || d.bestWindow.end !== e.bestWindow[1])) errs.push(`window ${d.bestWindow.start}-${d.bestWindow.end}`);
  console.log(errs.length ? "FAIL" : "ok  ", c.name, errs.join("; ")); if (errs.length) fail++;
}
// Reason with rain right now (screen 05): first part rainingNow, second the salt penalty
{ const { reasonKeys } = await import("../server/washIndex.ts");
  const k = reasonKeys([{ id: "dayRain", value: 15, detail: "" }, { id: "salt", value: 15, detail: "" }, { id: "rain24", value: 18, detail: "" }], "mid", true);
  const ok = k.join("+") === "reason.rainingNow+reason.salt"; console.log(ok ? "ok  " : "FAIL", "screen05 reason", k); if (!ok) fail++; }
// Screen 25: good day at +1 °C must still exclude outdoor self-service
{ const c = cases.find((x: any) => x.name === "screen25"); const d = scoreDay(c.hours, c.date); const ok = !advise({ ...d, rainingNow: false }).allowed({ type: "selfService", indoor: false }) && advise({ ...d, rainingNow: false }).allowed({ type: "tunnel", indoor: true }); console.log(ok ? "ok  " : "FAIL", "screen25 advise"); if (!ok) fail++; }
// Recommendation rules
const day = (tier: any, temp: number, rainingNow = false, salty = false) => ({ tier, tempAtBest: temp, rainingNow, saltyRoads: salty } as any);
const checks: [string, boolean][] = [
  ["excellent +14: outdoor self-service allowed", advise(day("excellent", 14)).allowed({ type: "selfService", indoor: false })],
  ["good +1 °C: outdoor self-service NOT allowed", !advise(day("good", 1)).allowed({ type: "selfService", indoor: false })],
  ["mid: outdoor touchless NOT allowed", !advise(day("mid", 10)).allowed({ type: "touchless", indoor: false })],
  ["mid: indoor tunnel allowed", advise(day("mid", 10)).allowed({ type: "tunnel", indoor: true })],
  ["raining now on excellent day: indoor only", !advise(day("excellent", 14, true)).allowed({ type: "selfService", indoor: false })],
  ["poor: recommendWash false", advise(day("poor", -6)).recommendWash === false],
  ["salty roads: addUnderbody", advise(day("poor", -6, false, true)).addUnderbody],
];
for (const [n, ok] of checks) { console.log(ok ? "ok  " : "FAIL", n); if (!ok) fail++; }
if (fail) { console.error(`${fail} failed`); (globalThis as any).process?.exit(1); }
