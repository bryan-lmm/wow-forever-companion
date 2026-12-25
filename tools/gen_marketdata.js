// Writes MarketData.lua for Claude Companion: daily average prices for the Market, Herbs and crafting pages.
//
//   node tools/gen_marketdata.js --house 123 [--region us] [--faction horde] [--professions alchemy,tailoring] [--out <file>]
//
//   --house        your auction house's number on Umbral Market. Needed: there is no default.
//   --region       us or eu (default us)          --faction   horde or alliance (default horde)
//   --professions  whose recipes to load for the crafting page, comma separated (default alchemy)
//   --out          default: addon/ClaudeCompanion/MarketData.lua next to this folder
//
// Data by Umbral Market, https://umbralmarket.com/forever (the addon shows the credit). Their terms: not a price feed,
// personal charts only. So run it for yourself, once a day at most, and never publish or commit the file it writes.
//
//   items   = price, listed quantity, sold per day, change against yesterday and the daily history of: every herb,
//             everything the recipes make or need, the recipe scrolls, common raid goods, and the 140 most traded items
//   herbs   = item ids of the herbs            recipes = spell, name, product, yield, skill, reagents, scrolls, profession
// Set CC_FIXTURE=<dir> to read items.json, history.json and recipes.json from disk instead of the network (tests).
const fs = require('fs');
const path = require('path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 && process.argv[i + 1] ? process.argv[i + 1] : d; };
const FIX = process.env.CC_FIXTURE;
const house = arg('house'), region = arg('region', 'us'), faction = arg('faction', 'horde');
const professions = arg('professions', 'alchemy').split(',').map(x => x.trim().toLowerCase()).filter(Boolean);
const out = arg('out', path.join(__dirname, '..', 'addon', 'ClaudeCompanion', 'MarketData.lua'));
if (!FIX && !/^\d+$/.test(house || '')) { console.error('Say which auction house: --house <number>. See "Market prices" in the README.'); process.exit(2); }
const BASE = 'https://umbralmarket.com/api/forever/v1';
const CURATED = [13463, 13464, 13465, 13466, 13467, 13468, 8846, 8836, 8839, 8845, 8838, 3819, 13510, 13511, 13512, 13513,
  13444, 13446, 13452, 9206, 12820, 246948, 248821, 248822, 248823, 249399, 16203, 14344, 20725, 16204, 12360, 12363,
  12359, 7068, 7078, 7076, 7082, 7080, 12808, 14047, 14256, 12803, 7077, 251290, 251291, 248819, 274273, 274274, 274275,
  274276, 284871, 8925, 3372, 3371, 18256, 277153];
const get = async (name, u) => {
  if (FIX) return JSON.parse(fs.readFileSync(path.join(FIX, name + '.json'), 'utf8'));
  const r = await fetch(BASE + u, { headers: { 'User-Agent': 'claude-companion-addon' } });
  if (!r.ok) throw new Error(u + ' ' + r.status);
  return r.json();
};
const num = (v) => (typeof v === 'number' && isFinite(v)) ? v : null;
// the recipes endpoint as a plain list of objects, whatever wrapper it comes in
function recipeList(j) {
  if (!j) return [];
  let rows = Array.isArray(j) ? j : (j.recipes || j.rows || j.items || j.data);
  if (!Array.isArray(rows)) rows = Object.values(j).filter(Array.isArray).sort((a, b) => b.length - a.length)[0] || [];
  if (Array.isArray(j.fields) && rows.length && Array.isArray(rows[0])) {
    rows = rows.map(r => Object.fromEntries(j.fields.map((f, i) => [f, r[i]])));
  }
  const res = [];
  for (const r of rows) {
    if (!r || typeof r !== 'object') continue;
    const sp = num(r.spell), id = num(r.product);
    if (!sp || !id) continue;
    const rg = [];
    for (const x of (Array.isArray(r.reagents) ? r.reagents : [])) {
      const rid = Array.isArray(x) ? num(x[0]) : num(x && (x.id || x.item));
      const cnt = Array.isArray(x) ? num(x[1]) : num(x && (x.count || x.qty || x.n));
      if (rid) rg.push([rid, cnt || 1]);
    }
    if (!rg.length) continue;
    const tb = (Array.isArray(r.taught_by) ? r.taught_by : (r.taught_by ? [r.taught_by] : [])).map(num).filter(Boolean);
    res.push({ sp, n: String(r.name || ('spell ' + sp)), id, y: num(r.qty) || 1, sk: num(r.skill), r: rg, tb });
  }
  return res;
}
(async () => {
  const h = await get('history', `/history?region=${region}&house=${house}`);
  const s = await get('items', `/items?region=${region}&set=B&faction=${faction}`);
  const recipes = [];
  for (const p of professions) {
    try { for (const r of recipeList(await get('recipes', '/recipes?profession=' + encodeURIComponent(p)))) recipes.push({ ...r, prof: p[0].toUpperCase() + p.slice(1) }); }
    catch (e) { console.error('WARNING ' + p + ' recipes not read: ' + e.message); }
  }
  const F = Object.fromEntries(s.fields.map((f, i) => [f, i]));
  const by = {};
  for (const r of s.rows) if (!r[F.bkey] && !r[F.sfx]) by[r[F.id]] = r;
  const vol = Object.values(by).filter(r => r[F.sold_per_day] >= 20 && h.items[r[F.id]])
    .map(r => [r[F.id], r[F.mkt] * r[F.sold_per_day]]).sort((a, b) => b[1] - a[1]).slice(0, 140).map(x => x[0]);
  const herbs = Object.values(by).filter(r => r[F.cls] === 7 && r[F.sub] === 9 && (r[F.mkt] > 0) && ((r[F.sold_per_day] || 0) > 0 || (r[F.qty] || 0) > 0))
    .map(r => r[F.id]).sort((a, b) => a - b);
  const rids = [];
  for (const r of recipes) { rids.push(r.id); for (const x of r.r) rids.push(x[0]); for (const t of r.tb) rids.push(t); }
  const ids = [...new Set([...CURATED, ...herbs, ...rids, ...vol])];
  const mi = h.fields.indexOf('mkt');
  const q = (v) => JSON.stringify(String(v));
  const L = [];
  L.push('-- Generated by gen_marketdata.js on ' + new Date().toISOString() + '. Daily average prices (copper), Umbral Market.');
  L.push('-- Data by Umbral Market, https://umbralmarket.com/forever. Not a price feed: personal charts only.');
  L.push('ClaudeCompanionMarketData = {');
  L.push(' v = 2,');
  L.push(' ts = ' + (s.ts || h.ts || Math.floor(Date.now() / 1000)) + ',');
  L.push(' days = {' + h.days.join(',') + '},');
  L.push(' items = {');
  let n = 0;
  const have = {};
  for (const id of ids) {
    const r = by[id], hh = h.items[id];
    if (!r) continue;
    const mkt = Math.round(r[F.mkt] || 0);
    if (!(mkt > 0)) continue;
    const vals = (hh || []).map(d => (d && d[mi] != null) ? Math.round(d[mi]) : null);
    // change against the last full day: the final entry of `days` is today, still filling
    let prev = null;
    for (let i = vals.length - 2; i >= 0; i--) if (vals[i]) { prev = vals[i]; break; }
    const chg = prev ? Math.round((mkt - prev) / prev * 1000) / 10 : null;
    L.push('  [' + q(id) + '] = { n = ' + q(r[F.name]) + ', q = ' + (r[F.q] || 1) + ', ic = ' + q(r[F.icon] || '') +
      ', mkt = ' + mkt + ', minp = ' + Math.round(r[F.minp] || 0) + ', qty = ' + Math.round(r[F.qty] || 0) +
      ', spd = ' + Math.round(r[F.sold_per_day] || 0) + (chg != null ? ', chg = ' + chg : '') +
      ', h = {' + vals.map(v => v == null ? 'false' : v).join(',') + '} },');
    have[id] = true;
    n++;
  }
  L.push(' },');
  L.push(' herbs = {' + herbs.filter(id => have[id]).join(',') + '},');
  L.push(' recipes = {');
  for (const r of recipes) {
    L.push('  { sp = ' + r.sp + ', n = ' + q(r.n) + ', prof = ' + q(r.prof) + ', id = ' + r.id + ', y = ' + r.y + (r.sk ? ', sk = ' + r.sk : '') +
      ', r = {' + r.r.map(x => '{' + x[0] + ',' + x[1] + '}').join(',') + '}' + (r.tb.length ? ', tb = {' + r.tb.join(',') + '}' : '') + ' },');
  }
  L.push(' },');
  L.push('}');
  fs.writeFileSync(out, L.join('\n') + '\n');
  const priced = recipes.filter(r => have[r.id]).length;
  console.log('wrote ' + out + ': ' + n + ' items, ' + h.days.length + ' days, ' + herbs.filter(id => have[id]).length + ' herbs, ' +
    recipes.length + ' recipes (' + priced + ' with a product price), ' + fs.statSync(out).size + ' bytes');
})().catch(e => { console.error('FAILED ' + e.message); process.exit(1); });
