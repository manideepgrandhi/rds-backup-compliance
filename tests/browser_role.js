// Headless check of the Compliance tab Resource / Role filters (run_tests.sh runs it when puppeteer-core + Chrome are available).
// Usage: node browser_role.js <report.html> -> JSON {checks, fails}; exit 1 on any failure.
const p = require('puppeteer-core'); const path = require('path');
const fails = []; let n = 0; const ok = (c, m) => { n++; if (!c) fails.push(m); };
const sleep = ms => new Promise(x => setTimeout(x, ms));
(async () => {
  const b = await p.launch({executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox']});
  const g = await b.newPage(); const errs = [];
  g.on('pageerror', e => errs.push(e.message));
  await g.setViewport({width: 1500, height: 1000});
  await g.goto('file://' + path.resolve(process.argv[2]), {waitUntil: 'load'});
  const sel = async (id, v) => { await g.select('#' + id, v); await sleep(50); };
  const reset = async () => { await g.click('#f-reset'); await sleep(50); };
  const DD = await g.evaluate(() => rbcUnpack(JSON.parse(document.getElementById('data').textContent)));
  const all = DD.rows.length;
  const ids = () => g.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].map(t => { const a = t.querySelector('a.go'); return a ? a.textContent : t.dataset.k; }).sort().join());
  const want = f => DD.rows.filter(f).map(r => r.identifier).sort().join();
  const lab = id => g.evaluate(id => { const e = document.getElementById(id); return e && e.closest('label') ? e.closest('label').firstChild.textContent.trim() : null; }, id);
  const hasGlobal = DD.rows.some(r => r.global_cluster && r.global_cluster !== 'unknown');
  ok(await g.evaluate(() => { const e = document.getElementById('f-role'); return !!e && !e.hidden && e.offsetParent !== null; }), 'Role filter visible' + (hasGlobal ? '' : ' (report has no Aurora global database)'));
  ok(await lab('f-role') === 'Role', 'filter labelled Role');
  ok(await lab('f-type') === 'Resource', 'filter labelled Resource');
  ok(await g.evaluate(() => !!document.querySelector('#comp label #f-global')) === hasGlobal, 'Aurora global DB filter only when an Aurora global database exists');
  const opts = await g.evaluate(() => [...document.querySelectorAll('#f-role option')].map(o => o.value + '=' + o.textContent).join('|'));
  const wopts = ['=All'].concat(['primary', 'secondary', 'replica', 'unknown'].filter(v => DD.rows.some(r => r.global_role === v)).map(v => v + '=' + v[0].toUpperCase() + v.slice(1))).join('|');
  ok(opts === wopts, 'Role options (' + opts + ')');
  const ths = await g.evaluate(() => [...document.querySelectorAll('#main > thead th')].map(t => t.textContent.replace(/\s*\u24d8$/, '')));
  ok(ths.includes('Resource') && ths.includes('Role') && !ths.includes('Type') && !ths.includes('Global role'), 'table headers Resource / Role');
  for (const eng of [...new Set(DD.rows.filter(r => /^oracle/.test(r.engine)).map(r => r.engine))]) {
    for (const role of ['replica', 'primary']) {
      if (!DD.rows.some(r => r.engine === eng && r.global_role === role)) continue;
      await sel('f-engine', eng); await sel('f-role', role);
      const got = await ids(); ok(got.length > 0 && got === want(r => r.engine === eng && r.global_role === role), 'Engine ' + eng + ' + Role ' + role + ' (' + got + ')');
      await reset();
    }
  }
  for (const role of ['secondary', 'replica', 'primary']) {
    if (!DD.rows.some(r => r.global_role === role)) continue;
    await sel('f-role', role);
    const got = await ids(); ok(got.length > 0 && got === want(r => r.global_role === role), 'Role ' + role + ' (' + got + ')');
    await reset();
  }
  for (const ty of [...new Set(DD.rows.map(r => r.type))]) {
    await sel('f-type', ty);
    const got = await ids(); ok(got.length > 0 && got === want(r => r.type === ty), 'Resource ' + ty + ' (' + got + ')');
    await reset();
  }
  ok((await ids()).split(',').length === all, 'reset shows all rows');
  ok(errs.length === 0, 'no JS errors: ' + errs.join(' | '));
  await b.close();
  console.log(JSON.stringify({checks: n, fails})); process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(JSON.stringify({checks: n, fails: fails.concat(String(e.stack || e))})); process.exit(1); });
