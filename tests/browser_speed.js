// Headless check of the v1.9.0 page speed-ups (run_tests.sh runs it on a report built with a small html-row-batch).
// Usage: node browser_speed.js <report.html> <batch> [screenshot-dir] -> JSON {checks, fails}; exit 1 on any failure.
// Checks: rows arrive html-row-batch at a time on scroll while counts / cards / Export CSV cover every row; a filter
// change starts again from one batch; detail rows are built on first open with the full content; the search waits
// for a typing pause; the packed page data decodes to plain rows (no pack keys left).
const p = require('puppeteer-core'); const path = require('path'), fs = require('fs');
const fails = []; let n = 0; const ok = (c, m) => { n++; if (!c) fails.push(m); };
const sleep = ms => new Promise(x => setTimeout(x, ms));
(async () => {
  const file = path.resolve(process.argv[2]), batch = +process.argv[3], shots = process.argv[4];
  if (shots) fs.mkdirSync(shots, {recursive: true});
  const b = await p.launch({executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox']});
  const g = await b.newPage(); const errs = [];
  g.on('pageerror', e => errs.push(e.message)); g.on('console', m => m.type() === 'error' && errs.push(m.text()));
  await g.setViewport({width: 1500, height: 300});   // short window: the last rows of a batch start below the fold
  await g.goto('file://' + file, {waitUntil: 'load'}); await sleep(200);
  await g.evaluate(() => { window.__csv = []; const o = URL.createObjectURL; URL.createObjectURL = x => { x.arrayBuffer().then(a => window.__csv.push(new TextDecoder('utf-8', {ignoreBOM: true}).decode(a))); return o(x); }; });
  const D = await g.evaluate(() => rbcUnpack(JSON.parse(document.getElementById('data').textContent)));
  const raw = await g.evaluate(() => JSON.parse(document.getElementById('data').textContent));
  ok(raw.pack === 1 && raw.row_batch === batch, 'page data is packed and carries html-row-batch ' + batch + ' (got ' + raw.row_batch + ')');
  ok(Array.isArray(D.rows) && D.rows.length > batch && D.rows.every(r => typeof r.identifier === 'string' && Array.isArray(r.csv)), 'decoded rows are plain objects (' + D.rows.length + ' rows, batch ' + batch + ')');
  ok(D.rows.every(r => !r.recovery_points || r.recovery_points.every(x => !('@' in x) && typeof x.id === 'string' && 'counted' in x)), 'recovery points rebuilt from the shared Backups data');
  const st = () => g.evaluate(() => ({rows: document.querySelectorAll('#main tbody tr.res').length, dets: document.querySelectorAll('#main tbody tr.det').length,
    built: [...document.querySelectorAll('#main tbody tr.det')].filter(d => d.firstChild.hasChildNodes()).length,
    count: document.getElementById('f-count').textContent, res: +document.querySelector('.card[data-k="resources"] .v').textContent,
    regionTotal: (document.querySelector('#regions tfoot tr th:nth-child(2)') || {}).textContent}));
  const all = D.rows.length;
  let s = await st();
  if (shots) await g.screenshot({path: path.join(shots, 'first_batch.png'), fullPage: true});
  ok(s.rows === batch && s.dets === batch, 'first batch only: ' + s.rows + ' rows (batch ' + batch + ')');
  ok(s.built === 0, 'no detail built before a row is opened (' + s.built + ')');
  ok(s.count === all + ' of ' + all + ' shown' && s.res === all && s.regionTotal === String(all), 'counts, cards and region totals cover every row: ' + s.count + ' / ' + s.res + ' / ' + s.regionTotal);
  // Export CSV (all columns) covers every filtered row, not only the shown ones
  await g.click('#f-csv'); await sleep(50); await g.click('#cp [data-a=go]'); await sleep(300);
  const csv = await g.evaluate(() => window.__csv.pop() || '');
  ok(csv.split('\r\n').filter(Boolean).length === all + 1, 'Export CSV has every row (' + (csv.split('\r\n').filter(Boolean).length - 1) + ' of ' + all + ')');
  if (process.env.CSV_CMP) ok(csv === fs.readFileSync(process.env.CSV_CMP, 'utf8').replace(/^\ufeff/, '').replace(/\r?\n/g, '\r\n').replace(/^/, '\ufeff'),
    'Export CSV (all columns) is byte-identical to ' + path.basename(process.env.CSV_CMP) + ' apart from the BOM / CRLF the page always writes');
  // scroll to the end until everything is in; each step adds at most one batch
  let prev = s.rows, steps = 0, grew = true;
  while (s.rows < all && steps < all) { await g.evaluate(() => window.scrollTo(0, document.body.scrollHeight)); await sleep(150); s = await st(); steps++;
    if (s.rows <= prev || (s.rows !== all && s.rows % batch !== 0)) grew = false; prev = s.rows; }
  ok(s.rows === all, 'scrolling to the end shows every row (' + s.rows + ' of ' + all + ' after ' + steps + ' scrolls)');
  ok(grew && steps >= 1, 'rows arrive in whole batches (' + steps + ' scrolls)');
  // a filter change starts from one batch again
  await g.evaluate(() => window.scrollTo(0, 0));
  const nc = D.rows.filter(r => r.status === 'NON-COMPLIANT').length;
  await g.select('#f-status', 'NON-COMPLIANT'); await sleep(150); s = await st();
  ok(s.rows === Math.min(batch, nc) && s.count === nc + ' of ' + all + ' shown', 'status filter: first batch of the filtered rows, count ' + s.count);
  await g.select('#f-status', ''); await sleep(150);
  // detail on first open, same content the row carries
  await g.click('#main tbody tr.res td.gaps'); await sleep(100);
  const det = await g.evaluate(() => { const d = document.querySelector('#main tbody tr.det'); return {hidden: d.hidden, txt: d.textContent, rp: d.querySelectorAll('table.rpd tbody tr').length}; });
  const r0 = D.rows[0];
  ok(!det.hidden && /Gaps:/.test(det.txt) && det.rp === (r0.recovery_points || []).length, 'first open builds the detail (' + det.rp + ' recovery points of ' + (r0.recovery_points || []).length + ')');
  await g.click('#main tbody tr.res td.gaps'); await sleep(50); await g.click('#main tbody tr.res td.gaps'); await sleep(50);
  ok(await g.evaluate(() => document.querySelector('#main tbody tr.det').textContent) === det.txt, 'reopening keeps the same detail');
  // search waits for a typing pause, then filters
  const q = r0.identifier;
  await g.$eval('#f-q', (e, v) => { e.value = v; e.dispatchEvent(new Event('input')); }, q);
  const early = (await st()).count; await sleep(400); const late = (await st()).count;
  const want = D.rows.filter(r => [r.identifier, r.engine, r.engine_version, r.region, r.account_id, r.account_name].join('\n').toLowerCase().indexOf(q.toLowerCase()) >= 0).length;
  ok(early === all + ' of ' + all + ' shown', 'search has not run while typing (' + early + ')');
  ok(+late.split(' ')[0] >= want && +late.split(' ')[0] < all, 'search ran after the pause (' + late + ')');
  ok(errs.length === 0, 'page errors: ' + errs.join(' | '));
  await b.close();
  console.log(JSON.stringify({checks: n, fails}));
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(JSON.stringify({checks: n, fails: fails.concat(String(e && e.stack || e))})); process.exit(1); });
