// Headless check of the backup compliance HTML (run_tests.sh runs it when puppeteer-core + Chrome are available).
// Usage: node browser_check.js <report.html> [screenshot-dir] -> JSON {checks, fails}; exit 1 on any failure.
const p = require('puppeteer-core'); const path = require('path'), fs = require('fs'), os = require('os');
const fails = []; let n = 0; const ok = (c, m) => { n++; if (!c) fails.push(m); };
const sleep = ms => new Promise(x => setTimeout(x, ms));
const SEARCH_SETTLE = 400;   // the Compliance search runs once typing pauses (SEARCH_WAIT_MS = 200 in lib/backup_page.js); wait past it
(async () => {
  const file = path.resolve(process.argv[2]), shots = process.argv[3];
  if (shots) fs.mkdirSync(shots, {recursive: true});
  const b = await p.launch({executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox']});
  const g = await b.newPage(); const errs = [], net = [];
  g.on('pageerror', e => errs.push(e.message)); g.on('console', m => m.type() === 'error' && errs.push(m.text()));
  await g.setRequestInterception(true);
  g.on('request', q => { if (!/^(file|blob|data):/.test(q.url())) net.push(q.url()); q.continue(); });
  await g.setViewport({width: 1500, height: 1000});
  await g.goto('file://' + file, {waitUntil: 'load'});
  await g.evaluate(() => { window.__csv = []; const o = URL.createObjectURL; URL.createObjectURL = b => { b.arrayBuffer().then(a => window.__csv.push(new TextDecoder('utf-8', {ignoreBOM: true}).decode(a))); return o(b); }; });
  const st = () => g.evaluate(() => {
    const card = k => +document.querySelector('.card[data-k="' + k + '"] .v').textContent;
    return {rows: document.querySelectorAll('#main tbody tr.res').length, res: card('resources'), comp: card('compliant'), nc: card('non-compliant'),
      due: card('not-yet-due'), regions: [...document.querySelectorAll('#regions tbody tr')].map(t => t.dataset.k),
      foot: document.querySelector('#regions tfoot tr').textContent, count: document.getElementById('f-count').textContent,
      head: document.body.innerHTML.split('<div class="tabs">')[0]}; });
  const csvGo = async b => { await g.click(b); await sleep(50); await g.click('#cp [data-a=go]'); await sleep(200); };
  const sel = async (id, v) => { await g.select('#' + id, v); await sleep(50); };
  let s = await st();
  ok(s.rows === s.res && s.rows > 0, 'rows = resources card');
  ok(!/(us|eu|ap|ca)-[a-z]+-\d/.test(s.head), 'no region names above the tabs');
  ok(!s.regions.some(k => /ca-central-1/.test(k)), 'empty region not listed');
  const all = s.rows;
  const mobile = async name => { if (!shots) return; await g.setViewport({width: 390, height: 844}); await sleep(100);
    await g.screenshot({path: path.join(shots, name + '_mobile.png'), fullPage: true}); await g.setViewport({width: 1500, height: 1000}); await sleep(50); };
  const shot = async name => { if (!shots) return; await g.screenshot({path: path.join(shots, name + '_desktop.png'), fullPage: true}); await mobile(name); };
  await shot('main_table');
  const DD = await g.evaluate(() => rbcUnpack(JSON.parse(document.getElementById('data').textContent)));
  // header text without the trailing info icon (Latest weekly / Latest monthly / PITR carry one)
  const ths = await g.evaluate(() => [...document.querySelectorAll('#main > thead th')].map(t => t.textContent.replace(/\s*\u24d8$/, '')));
  ok(ths.includes('Created') && ths.includes('Weekly') && ths.includes('Latest weekly') && ths.includes('Monthly') && ths.includes('Latest monthly'), 'Created / Weekly / Latest weekly / Monthly / Latest monthly columns');
  ok(DD.cfg.yearly > 0 ? ths.includes('Yearly') : !ths.includes('Yearly'), 'Yearly column only when yearly > 0 (' + DD.cfg.yearly + ')');
  ok(await g.evaluate(() => [...document.querySelectorAll('#main td.cr')].some(t => / days$/.test(t.textContent))), 'Created cell shows age in days');
  const nydN = DD.rows.filter(r => r.status === 'NOT YET DUE').length;
  ok(DD.rows.filter(r => r.status === 'NOT YET DUE').every(r => !/not yet due/i.test(r.gsum || '')),
    'NOT YET DUE rows do not repeat that in the Issues summary');
  ok(await g.evaluate(() => [...document.querySelectorAll('#f-show option')].every(o => o.value !== 'nyd' && o.textContent !== 'Not yet due')),
    'Issue dropdown has no Not yet due option');
  // Issue filter: one "Due" option (latest weekly or latest monthly DUE); the latest missed options were removed
  const issueOpts = await g.evaluate(() => [...document.querySelectorAll('#f-show option')].map(o => [o.value, o.textContent, o.title]));
  const io = issueOpts.map(o => o[0]).join(',');
  ok(io === ',warn,retmis,excess,overret,due', 'Issue dropdown: All, Points not counted, Retention mismatch, Excess backups, Holds more than retention, Due (' + io + ')');
  ok(issueOpts.some(o => o[0] === 'due' && o[1] === 'Due'), 'Issue dropdown has Due');
  ok(!issueOpts.some(o => /miss/.test(o[0]) || /missed|Latest (weekly|monthly) due/.test(o[1])), 'Issue dropdown has no latest weekly / monthly due or missed options');
  ok(issueOpts.some(o => o[0] === 'due' && o[2] === 'Latest weekly or monthly slot still open with no AWS Backup point yet, for a slot after the server was created; take an on-demand AWS Backup by Tuesday 5:30 AM IST so it counts. See the Latest weekly / Latest monthly columns for which one.'),
    'Due option has the fixed hover tip');
  const dueN = DD.rows.filter(r => (r.latest_weekly && r.latest_weekly.st === 'DUE') || (r.latest_monthly && r.latest_monthly.st === 'DUE')).length;
  await sel('f-show', 'due');
  ok((await st()).rows === dueN, 'Show: Due (' + (await st()).rows + ' = ' + dueN + ')');
  await sel('f-show', '');
  // fixture with known DUE / MISSED rows, so the Due filter is checked against rows that are really there
  {
    const tmp = path.join(os.tmpdir(), 'rbc_due_fixture.html');
    const html = fs.readFileSync(file, 'utf8');
    const m = html.match(/<script id="data" type="application\/json">([\s\S]*?)<\/script>/);
    const data = JSON.parse(JSON.stringify(require('./page_data').pageData(html)));
    const base = data.rows.filter(r => r.latest_weekly && r.latest_monthly);
    ok(base.length >= 4, 'due fixture: at least 4 rows with latest weekly / monthly (' + base.length + ')');
    if (base.length >= 4) {
      data.rows = base.slice(0, 4).map((r, i) => Object.assign({}, r, {identifier: 'due-fx-' + i, exception: 'no', exception_types: null}));   // fixture rows without exceptions
      data.rows[0].latest_weekly = Object.assign({}, data.rows[0].latest_weekly, {st: 'DUE'});
      data.rows[0].latest_monthly = Object.assign({}, data.rows[0].latest_monthly, {st: 'OK'});
      data.rows[1].latest_weekly = Object.assign({}, data.rows[1].latest_weekly, {st: 'MISSED'});
      data.rows[1].latest_monthly = Object.assign({}, data.rows[1].latest_monthly, {st: 'DUE'});
      data.rows[2].latest_weekly = Object.assign({}, data.rows[2].latest_weekly, {st: 'DUE'});
      data.rows[2].latest_monthly = Object.assign({}, data.rows[2].latest_monthly, {st: 'DUE'});
      data.rows[3].latest_weekly = Object.assign({}, data.rows[3].latest_weekly, {st: 'OK'});
      data.rows[3].latest_monthly = Object.assign({}, data.rows[3].latest_monthly, {st: 'MISSED'});
      const json = JSON.stringify(data).replace(/</g, '\u003c');
      fs.writeFileSync(tmp, html.slice(0, m.index) + '<script id="data" type="application/json">' + json + '<\/script>' + html.slice(m.index + m[0].length));
      const g3 = await b.newPage();
      g3.on('pageerror', e => errs.push('due fixture: ' + e.message));
      await g3.setViewport({width: 1500, height: 1000});
      await g3.goto('file://' + tmp, {waitUntil: 'load'});
      await g3.select('#f-show', 'due'); await sleep(50);
      const got = (await g3.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].map(tr => (String((tr.children[3] || {}).innerText || '').match(/due-fx-\d/) || [''])[0]))).sort().join(',');
      ok(got === 'due-fx-0,due-fx-1,due-fx-2', 'due fixture: Due shows weekly DUE, monthly DUE and both DUE, not MISSED / OK rows (' + got + ')');
      await g3.close();
    }
  }
  // new rule: the default fleet has no NOT YET DUE server, so the Status dropdown may not offer it
  const nydOpt = await g.evaluate(() => [...document.querySelectorAll('#f-status option')].some(o => o.value === 'NOT YET DUE'));
  if (nydOpt) await sel('f-status', 'NOT YET DUE');
  s = await st();
  ok(nydN > 0 ? (nydOpt && s.rows === nydN && s.due === nydN) : (!nydOpt && s.rows === DD.rows.length), 'status filter NOT YET DUE (' + s.rows + ')');
  ok(nydN === 0 || await g.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].every(tr => /NOT YET DUE/.test((tr.querySelector('td[class*="s-"]') || {}).textContent || ''))), 'status filter NOT YET DUE: every visible row has that status');
  // detail rows are built when a row is first opened (v1.9.0): open every row, check, close them again
  const toggleAll = () => g.evaluate(() => document.querySelectorAll('#main tbody tr.res').forEach(tr => tr.click()));
  await toggleAll();
  ok(nydN === 0 || await g.evaluate(() => [...document.querySelectorAll('#main tbody tr.det')].every(tr => /full on/.test(tr.textContent))), 'not yet due rows show "full on <date>"');
  await toggleAll();
  ok(await g.evaluate(() => [...document.querySelectorAll('#main tbody td')].some(t => /so far \(target \d+\)/.test(t.textContent))), 'building-up cells show "x/y so far (target z)"');
  await shot('not_yet_due_filter');
  await g.click('#f-reset'); await sleep(50);
  // A NON-COMPLIANT young server still has not_yet_due / Building-up text; Status must not list it
  // new rule: a building-up server is COMPLIANT; the fixture turns a copy of it NON-COMPLIANT to check the Status filter
  const srcNyd = DD.rows.find(r => r.status === 'NOT YET DUE' && r.not_yet_due) || DD.rows.find(r => r.not_yet_due && /so far/.test(JSON.stringify(r.cc || r.cells || '')));
  ok(!!srcNyd, 'fixture source: a row with Building-up text');
  if (srcNyd) {
    const tmp = path.join(os.tmpdir(), 'rbc_nyd_fixture.html');
    let html = fs.readFileSync(file, 'utf8');
    const m = html.match(/<script id="data" type="application\/json">([\s\S]*?)<\/script>/);
    const data = require('./page_data').pageData(html);   // packed page data, decoded (the fixture is written back as plain JSON)
    const fx = JSON.parse(JSON.stringify(data.rows.find(r => r.identifier === srcNyd.identifier && r.account_id === srcNyd.account_id)));
    fx.identifier = 'young-missing-pg'; fx.status = 'NON-COMPLIANT'; fx.gaps = 'daily 5/7 missing Mon 23 Nov';
    data.rows.push(fx);
    const fy = JSON.parse(JSON.stringify(fx)); fy.identifier = 'young-nothing-owed-pg'; fy.status = 'NOT YET DUE'; fy.gaps = '';
    data.rows.push(fy);   // a server with nothing owed yet, so the Status dropdown offers NOT YET DUE
    const json = JSON.stringify(data).replace(/</g, '\\u003c');
    html = html.slice(0, m.index) + '<script id="data" type="application/json">' + json + '</script>' + html.slice(m.index + m[0].length);
    fs.writeFileSync(tmp, html);
    const g2 = await b.newPage();
    g2.on('pageerror', e => errs.push('fixture: ' + e.message));
    await g2.setViewport({width: 1500, height: 1000});
    await g2.goto('file://' + tmp, {waitUntil: 'load'});
    const idsOf = page => page.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].map(tr => String((tr.children[3] || {}).innerText || '')));
    await g2.select('#f-status', 'NOT YET DUE');
    const ids = await idsOf(g2);
    ok(ids.some(t => t.includes('young-nothing-owed-pg')) && !ids.some(t => t.includes('young-missing-pg')),
      'Status NOT YET DUE excludes NON-COMPLIANT young server');
    await g2.close();
  }
  // Phone width: Status and Issue stay fully on screen (no sideways scroll of the filter bar)
  await g.setViewport({width: 390, height: 844}); await sleep(100);
  const fit = await g.evaluate(() => {
    const box = id => {
      const el = document.getElementById(id), lab = el && el.closest('label');
      if (!el || !lab) return {ok: false};
      const r = lab.getBoundingClientRect(), vw = window.innerWidth, vh = window.innerHeight;
      return {ok: r.left >= -1 && r.right <= vw + 1 && r.top >= -1 && r.bottom <= vh + 1 && r.width > 40 && el.getBoundingClientRect().width > 40,
        left: Math.round(r.left), right: Math.round(r.right), vw, w: Math.round(r.width)};
    };
    return {status: box('f-status'), show: box('f-show')};
  });
  ok(fit.status.ok && fit.show.ok, 'Status and Issue fully visible at 390px (' + JSON.stringify(fit) + ')');
  await shot('nyd_filters_390');
  await g.setViewport({width: 1500, height: 1000}); await sleep(50);
  await sel('f-show', 'warn'); s = await st();
  ok(s.rows === DD.rows.filter(r => r.warnings).length, 'Show: Retention warnings');
  ok(await g.evaluate(() => [...document.querySelectorAll('#main .warn:not([class*="yl-"])')].every(w => /retention doesn't match/.test(w.textContent))), 'yellow retention warning text');
  await g.click('#f-reset'); await sleep(50);
  await sel('f-status', 'NOT YET DUE'); await csvGo('#f-csv');
  const ncsv = await g.evaluate(() => window.__csv[window.__csv.length - 1]).then(t => t.replace(/^\ufeff/, '').trim().split('\r\n').map((l, i) => i ? l : l.replace(/"/g, '')));
  ok(/,not_yet_due,/.test(ncsv[0]) && /,created_utc,age_days,/.test(ncsv[0]) && /,weekly_found,weekly_expected,weekly_target,weekly_missing,weekly_full_on,latest_weekly,/.test(ncsv[0]) && /,monthly_found,monthly_expected,monthly_target,monthly_missing,monthly_full_on,latest_monthly,/.test(ncsv[0]) && (DD.cfg.yearly > 0) === /,yearly_status,/.test(ncsv[0]), 'filtered csv: created / age / not_yet_due / latest_weekly / latest_monthly, yearly only when on');
  await g.click('#f-reset'); await sleep(50);
  // v1.3.1: unfiltered HTML export == the script's CSV (same header, same cells, same quoting)
  await csvGo('#f-csv');
  const fullCsv = await g.evaluate(() => window.__csv[window.__csv.length - 1]);
  if (process.env.CSV_CMP) ok(fullCsv.replace(/^\ufeff/, '').replace(/\r\n/g, '\n').trim() === fs.readFileSync(process.env.CSV_CMP, 'utf8').replace(/^\ufeff/, '').replace(/\r\n/g, '\n').trim(), 'HTML CSV export == script CSV');
  // v1.3.1: compact count cells, one-line gaps, expandable detail row
  const cx = await g.evaluate(() => ({miss: [...document.querySelectorAll('#main tr.res .miss')].every(m => /^\d+ missing$/.test(m.textContent) && m.closest('td').title.length > 0),
    nmiss: document.querySelectorAll('#main tr.res .miss').length, det: document.querySelectorAll('#main tr.det').length,
    hidden: [...document.querySelectorAll('#main tr.det')].every(d => d.offsetParent === null || getComputedStyle(d).display === 'none'),
    oneline: [...document.querySelectorAll('#main tr.res td.gaps')].every(t => !/\n/.test(t.textContent)),
    fixed: getComputedStyle(document.querySelector('#main table, table#main')).tableLayout === 'fixed'}));
  ok(cx.nmiss > 0 && cx.miss, 'red "N missing" tags with tooltip (' + cx.nmiss + ')');
  ok(cx.det === all && cx.hidden, 'one hidden detail row per resource');
  ok(cx.oneline, 'gaps one-line summary'); ok(cx.fixed, 'fixed table layout');
  await g.click('#main tr.res td.gaps'); await sleep(80);
  const op1 = await g.evaluate(() => { const d = document.querySelector('#main tr.res').nextElementSibling; return {vis: d.offsetParent !== null, rp: /Recovery point/i.test(d.textContent), car: document.querySelector('#main tr.res .car').getAttribute('aria-expanded')}; });
  ok(op1.vis && op1.rp && op1.car === 'true', 'row click expands detail with recovery-point diagnostics');
  await g.evaluate(() => { document.querySelectorAll('.tw').forEach(w => { w.scrollLeft = 0; }); window.scrollTo(0, 0); }); await sleep(50);
  await shot('row_expanded');
  await g.focus('#main tr.res .car'); await g.keyboard.press('Enter'); await sleep(80);
  ok(await g.evaluate(() => document.querySelector('#main tr.res').nextElementSibling.offsetParent === null), 'caret Enter collapses');
  await sel('f-status', 'NON-COMPLIANT'); s = await st();
  ok(s.rows === s.nc && s.comp === 0 && s.rows > 0, 'status filter NON-COMPLIANT');
  await csvGo('#f-csv');
  const csv = await g.evaluate(() => window.__csv[window.__csv.length - 1]);
  const lines = csv.replace(/^\ufeff/, '').trim().split('\r\n');
  ok(csv.charCodeAt(0) === 0xfeff, 'csv BOM'); ok(lines.length === s.rows + 1, 'csv has filtered rows only (' + lines.length + ')');
  ok(/^"account_id","region","identifier"/.test(lines[0]) && !lines[0].replace(/"/g, '').split(',').some(c => /(^|_)arn$|^env|owner|^app|notes?$/i.test(c)), 'csv header');
  ok(lines.slice(1).every(l => /NON-COMPLIANT/.test(l)), 'csv rows all NON-COMPLIANT');
  await g.click('#f-reset'); await sleep(50);
  await sel('f-global', 'orders-global'); s = await st(); ok(s.rows === 2, 'global filter orders-global = 2 rows (' + s.rows + ')');
  await sel('f-global', '*none*'); s = await st(); ok(s.rows > 0 && s.rows < all, 'global filter None');
  // v1.5.0: global options order, Oracle never counted as global, PITR column, More count, localStorage, clickable cards
  ok(await g.evaluate(() => [...document.querySelectorAll('#f-global option')].slice(0, 3).map(o => o.textContent).join('|')) === 'All|All global databases|None', 'global options order');
  ok(await g.evaluate(() => [...document.querySelectorAll('#f-role option')].map(o => o.textContent).join('|')) === ['All'].concat(['primary', 'secondary', 'replica', 'unknown'].filter(v => DD.rows.some(r => r.global_role === v)).map(v => v[0].toUpperCase() + v.slice(1))).join('|'), 'role options: roles in the report, Primary|Secondary|Replica(|Unknown) order');
  const lab = id => g.evaluate(id => { const e = document.getElementById(id); return e ? e.closest('label').firstChild.textContent.trim() : null; }, id);
  ok(await lab('f-role') === 'Role' && await g.evaluate(() => { const e = document.getElementById('f-role'); return !e.hidden && e.offsetParent !== null; }), 'Role filter labelled Role and visible');
  ok(await lab('f-type') === 'Resource', 'Resource filter labelled Resource (was Type)');
  ok(ths.includes('Resource') && ths.includes('Role') && !ths.includes('Type') && !ths.includes('Global role'), 'main table headers Resource / Role (not Type / Global role)');
  const hasO = DD.rows.some(r => r.identifier === 'erp-oracle');
  await sel('f-global', '*any*'); ok(!hasO || !(await g.evaluate(() => /erp-oracle/.test(document.getElementById('main').textContent))), 'All global databases excludes Oracle');
  // v1.5.1: no More-filters toggle; every filter on the main row in the specified order
  const cord = await g.evaluate(() => [...document.querySelectorAll('#comp .filters label')].map(l => (l.querySelector('select,input') || {}).id).filter(Boolean).join());
  const gx = await g.evaluate(() => !!document.querySelector('#comp label #f-global'));
  ok(!(await g.$('details.more')) && cord === ['f-acct', 'f-region', 'f-type', 'f-engine'].concat(gx ? ['f-global'] : [], ['f-role'], ['f-status', 'f-show'], DD.exc ? ['f-exc'] : []).join(), 'compliance filters in order (' + cord + ')');
  // v1.5.3: Account filter / per-region / backups columns show name (number); value stays the id
  const anamed = DD.accounts.filter(a => a.name);
  ok(await g.evaluate(() => [...document.querySelectorAll('#f-acct option')].filter(o => o.value).every(o => {
    const a = rbcUnpack(JSON.parse(document.getElementById('data').textContent)).accounts.find(x => x.account === o.value);
    const want = a && a.name ? a.name + ' (' + a.account + ')' : (a && a.profile ? a.account + ' (' + a.profile + ')' : o.value);
    return o.value && o.textContent === want;
  })), 'f-acct labels are name (number) / number (profile)');
  if (anamed.length) {
    ok(await g.evaluate(id => { const o = [...document.querySelectorAll('#f-acct option')].find(x => x.value === id);
      return o && o.textContent.includes('(' + id + ')') && o.textContent !== id; }, anamed[0].account), 'f-acct named account shows name (number)');
    ok(await g.evaluate(lab => [...document.querySelectorAll('#regions tbody tr td:first-child')].some(t => t.textContent === lab),
      anamed[0].name + ' (' + anamed[0].account + ')'), 'per-region Account column shows name (number)');
  }
  const qName = await g.evaluate(() => { const n = rbcUnpack(JSON.parse(document.getElementById('data').textContent)).rows.find(r => r.account_name);
    if (!n) return null; document.getElementById('f-q').value = n.account_name; document.getElementById('f-q').dispatchEvent(new Event('input')); return n.account_name; });
  await sleep(SEARCH_SETTLE);
  ok(!qName || await g.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].length > 0), 'search matches account_name');
  await g.click('#f-reset'); await sleep(50);
  const hd = await g.evaluate(() => ['h-daily', 'h-weekly', 'h-monthly'].map(i => (document.getElementById(i) || {}).textContent || '').concat(document.querySelector('h1').textContent, document.querySelector('h1').title));
  ok(hd[0].startsWith('Daily: last ' + DD.cfg.daily + ' days, newest within ' + DD.cfg.daily_max_age_h + 'h') && new RegExp('retention ' + DD.cfg.weekly_retention_days + 'd').test(hd[1]) && new RegExp('last ' + DD.cfg.monthly + ' months, retention ' + DD.cfg.monthly_retention_days + 'd').test(hd[2]), 'header bullets from config');
  ok(/^RDS backup compliance · \d+ accounts?$/.test(hd[3]) && DD.accounts.every(a => hd[4].includes(a.account)) && !!(await g.$('#h-yearly')) === (DD.cfg.yearly > 0), 'title: N accounts, ids in tooltip, yearly bullet only when on');
  // picker: sticky header with Download / Cancel / All / None before the scrolling list
  await g.click('#f-csv'); await sleep(50);
  const pk = await g.evaluate(() => { const h = document.querySelector('#cp .cph'), l = document.querySelector('#cp .cpl');
    return [[...h.querySelectorAll('button')].map(b => b.dataset.a).join(), !!(h.compareDocumentPosition(l) & 4), getComputedStyle(h).position, getComputedStyle(l).overflowY]; });
  ok(pk[0] === 'go,x,all,none' && pk[1] && pk[2] === 'sticky' && pk[3] === 'auto', 'picker header buttons before scrolling list (' + pk + ')');
  await g.click('#cp [data-a=none]'); ok(await g.evaluate(() => [...document.querySelectorAll('#cp .cpl input')].every(b => !b.checked)), 'picker None');
  await g.click('#cp [data-a=all]'); ok(await g.evaluate(() => [...document.querySelectorAll('#cp .cpl input')].every(b => b.checked)), 'picker All');
  await g.click('#cp [data-a=x]'); ok(!(await g.$('#cp')), 'picker Cancel closes');
  await sel('f-global', '*none*'); ok(!hasO || await g.evaluate(() => /erp-oracle/.test(document.getElementById('main').textContent)), 'None includes Oracle');
  await sel('f-global', '');
  ok(await g.evaluate(HO => [...document.querySelectorAll('#main th')].some(t => /^PITR/.test(t.textContent)) && (!HO || !!document.querySelector('#main .pitr')), hasO), 'PITR column');
  await sel('f-status', 'COMPLIANT'); ok(await g.evaluate(() => JSON.stringify(localStorage).includes('COMPLIANT')), 'filters saved to localStorage');
  await g.click('#f-reset'); await sleep(50);
  await g.click('.card.cl[data-s]'); await sleep(50); ok(await g.evaluate(() => document.getElementById('f-status').value !== ''), 'clickable card sets Status');
  await g.click('#f-reset'); await sleep(50);
  await g.click('#f-reset'); await sleep(50);
  await sel('f-role', 'secondary'); s = await st(); ok(s.rows >= 1, 'role filter secondary');
  if (shots) await g.screenshot({path: path.join(shots, 'compliance_secondary_filter.png'), fullPage: true});
  await g.click('#f-reset'); await sleep(50); s = await st(); ok(s.rows === all, 'reset');
  ok(/All regions/.test(s.foot), 'per-region footer');
  const pc = () => g.evaluate(() => { const c = document.querySelector('.card[data-k="compliance"]'); return c ? c.textContent : ''; });
  const pcx = rs => { const due = rs.filter(r => r.status !== 'NOT YET DUE'), c = rs.filter(r => r.status === 'COMPLIANT').length;
    return (due.length ? Math.round(100 * c / due.length) + '%' : '-') + 'compliant (' + c + ' of ' + due.length + ')'; };
  let pct = await pc(); ok(pct.startsWith(pcx(DD.rows)) && (nydN === 0 || /not yet due, not counted/.test(pct)), 'compliance card (' + pct + ')');
  ok(await g.evaluate(() => { const f = document.querySelector('#comp .filters'), r = document.getElementById('regions'), m = document.getElementById('main');
    return !!(f.compareDocumentPosition(r) & 4) && !!(r.compareDocumentPosition(m) & 4) && document.querySelector('.card[data-k="compliance"]') === document.querySelector('#cards .card'); }), 'per-region table between filters and main table; % card first');
  const rhead = await g.evaluate(() => [...document.querySelectorAll('#regions thead th')].map(t => t.textContent));
  ok(rhead[rhead.length - 1] === '% compliant', 'per-region % compliant column');
  const acct0 = DD.rows[0].account_id; await sel('f-acct', acct0);
  pct = await pc(); ok(pct.startsWith(pcx(DD.rows.filter(r => r.account_id === acct0))), 'compliance card follows filters (' + pct + ')');
  ok(await g.evaluate(a => [...document.querySelectorAll('#regions tbody tr')].every(t => t.dataset.k.startsWith(a + '|')), acct0), 'per-region table follows filters');
  await g.click('#f-reset'); await sleep(50);
  const qn = async q => { await g.$eval('#f-q', (e, v) => { e.value = v; e.dispatchEvent(new Event('input')); }, q); await sleep(SEARCH_SETTLE); return (await st()).rows; };
  ok(await qn('ORDERS-AURORA') >= 1, 'search identifier (case-insensitive)');
  ok(await qn('postgres') === DD.rows.filter(r => /postgres/.test(r.engine)).length, 'search engine');
  ok(await qn('us-west-2') === DD.rows.filter(r => r.region === 'us-west-2').length, 'search region');
  ok(await qn(acct0) === DD.rows.filter(r => r.account_id === acct0).length, 'search account');
  const vlt = (DD.rows.flatMap(r => (r.recovery_points || []).map(p => p.vault)).filter(Boolean))[0];
  if (vlt) ok(await qn(vlt) === DD.rows.filter(r => (r.recovery_points || []).some(p => p.vault === vlt)).length, 'search vault (' + vlt + ')');
  ok(await qn('weekly-sat') > 0, 'search plan / rule');
  ok(await qn('no-such-thing-xyz') === 0, 'search no match');
  await g.click('#f-reset'); await sleep(50); ok((await st()).rows === all && await g.$eval('#f-q', e => e.value) === '', 'Compliance Reset clears search');
  for (const [v, f] of [['retmis', 'retention_mismatch'], ['excess', 'excess'], ['overret', 'over_retention']]) {
    await sel('f-show', v); const n2 = (await st()).rows, want = DD.rows.filter(r => r[f]).length;
    ok(n2 === want && n2 > 0, 'Show: ' + v + ' (' + n2 + ' = ' + want + ')');
    ok(await g.evaluate(() => [...document.querySelectorAll('#main tr.res')].every(tr => tr.querySelector('.ytag'))), 'Show ' + v + ': yellow tag in every row'); }
  await sel('f-show', 'excess');
  const openFirst = async () => { if (!await g.$eval('#main tr.res', tr => tr.classList.contains('open'))) await g.click('#main tr.res td.gaps'); await sleep(80); };
  await openFirst();
  ok(await g.evaluate(() => /weekly \d+ \(expected 4-5\)/.test(document.querySelector('#main tr.det').textContent)), 'excess detail "weekly N (expected 4-5)"');
  ok(await g.evaluate(() => { const d = document.querySelector('#main tr.det'); return d.querySelectorAll('table.rpd tr.yl').length > 0 && /expected 30d/.test(d.querySelector('tr.yl').title); }), 'mismatched recovery points highlighted yellow with title');
  await shot('excess_filter');
  await sel('f-show', 'overret');
  await openFirst();
  ok(await g.evaluate(() => /Holds more than retention:.*oldest/.test(document.querySelector('#main tr.det').textContent) && /Likely causes/.test(document.querySelector('#main tr.det').textContent)), 'over-retention detail names oldest backup + likely causes');
  await shot('over_retention_filter');
  await g.click('#main tr.res td.gaps'); await sleep(50);
  await g.click('#f-reset'); await sleep(50);
  // Backups tab via identifier link
  const has = await g.evaluate(() => !!document.querySelector('#main tr[data-k$="|orders-aurora-pg15"] a.go'));
  if (has) {
    await g.click('#main tr[data-k$="|orders-aurora-pg15"] a.go'); await sleep(100);
    const bt = () => g.evaluate(() => ({vis: document.getElementById('bk').offsetParent !== null,
      sec: Object.fromEntries([...document.querySelectorAll('#b-out h2:not([data-sec="settings"])')].map(h => [h.dataset.sec, +h.textContent.match(/\((\d+)\)/)[1]])),
      cols: [...document.querySelectorAll('#b-out table[data-sec="backup"] th')].map(t => t.textContent)}));
    let b12 = await bt(); ok(b12.vis, 'backups tab visible after click');
    ok(await g.evaluate(() => document.getElementById('b-res').value !== '*all*'), 'single resource selected after link click');
    ok(b12.sec.manual === 3, 'manual 12m = 3 (' + b12.sec.manual + ')'); ok(b12.sec.automated === 7, 'automated = 7 (' + b12.sec.automated + ')');
    ok(b12.cols.includes('Created (IST)') && b12.cols.includes('Created (UTC)') && b12.cols.includes('Class'), 'backup cols UTC+IST+class');
    const setv = await g.evaluate(() => { const t = document.getElementById('b-settings'); return t ? Object.fromEntries([...t.querySelectorAll('tr')].map(r => [r.children[0].textContent, r.children[1].textContent])) : null; });
    ok(!!setv, 'retention settings section for one resource');
    if (setv) { ok(/^\d+ days$/.test(setv['RDS automated retention']), 'settings: RDS retention (' + setv['RDS automated retention'] + ')');
      ok(/^(\d\d:\d\d-\d\d:\d\d|-)$/.test(setv['Preferred backup window (UTC)']), 'settings: backup window (' + setv['Preferred backup window (UTC)'] + ')');
      ok(/^(Yes|No|-)$/.test(setv['Copy tags to snapshots']), 'settings: copy tags');
      ok(/weekly 35d/.test(setv['AWS Backup retention seen']) && /monthly 365d/.test(setv['AWS Backup retention seen']), 'settings: AWS Backup retention per class');
      ok(/\//.test(setv['Backup plan / rule']) || setv['Backup plan / rule'] === '-', 'settings: plan / rule'); }
    if (shots) { await g.evaluate(() => document.getElementById('b-settings').scrollIntoView()); await shot('resource_retention'); }
    if (shots) await g.screenshot({path: path.join(shots, 'backups_tab_12m.png'), fullPage: true});
    // v1.4.0: yellow rows for wrong-retention points / automated backups kept past retention, with the reason as title
    ok(await g.evaluate(() => [...document.querySelectorAll('#b-out table[data-sec="backup"] tr.yl')].some(t => /weekly point has 35d, expected 30d/.test(t.title))), 'single view: wrong-retention points yellow');
    // v1.4.0: Account works in single view (narrows the Resource list; a resource in another account switches to All)
    const rk = await g.$eval('#b-res', e => e.value), ra0 = rk.split('|')[0];
    ok(await g.evaluate(() => document.getElementById('b-acct').closest('label').style.display !== 'none'), 'Account dropdown visible in single view');
    const others = DD.rows.map(r => r.account_id).filter(a => a !== ra0);
    if (others.length) { await sel('b-acct', others[0]);
      const ax = await g.evaluate(() => ({res: document.getElementById('b-res').value, vis: [...document.querySelectorAll('#b-res option')].filter(o => !o.disabled && o.value !== '*all*').map(o => o.value.split('|')[0])}));
      ok(ax.res === '*all*' && ax.vis.length > 0 && ax.vis.every(a => a === others[0]), 'Account in single view: other account -> All, list narrowed');
      await sel('b-acct', ''); await sel('b-res', rk); }
    await sel('b-acct', ra0); ok(await g.$eval('#b-res', e => e.value) === rk, 'Account in single view: same account keeps the resource'); await sel('b-acct', '');
    // v1.4.0: Backups search (single view: snapshot id / vault; resource fields match everything)
    const bqs = async q => { await g.$eval('#b-q', (e, v) => { e.value = v; e.dispatchEvent(new Event('input')); }, q); await sleep(50); };
    await bqs('job-orders'); let bqv = await bt(); ok(!bqv.sec.manual && !bqv.sec.automated && bqv.sec.backup > 0, 'Backups search by recovery point id (single view)');
    await bqs('orders-aurora-pg15'); bqv = await bt(); ok(bqv.sec.manual === b12.sec.manual, 'Backups search by resource identifier');
    await bqs('');
    // Backups Reset: every dropdown (Resource -> All), the search and the order
    await sel('b-kind', 'manual'); await sel('b-period', 'o90'); await sel('b-acct', ra0); await bqs('zz');
    await g.click('#b-reset'); await sleep(50);
    const rv = await g.evaluate(() => ['b-res', 'b-kind', 'b-period', 'b-acct', 'b-region', 'b-engine', 'b-src', 'b-q'].map(i => document.getElementById(i).value).join());
    ok(rv === '*all*,,12,,,,,', 'Backups Reset clears every dropdown + search (' + rv + ')');
    ok(await g.evaluate(() => { const r = [...document.querySelectorAll('#b-out table[data-sec="all"] tbody tr')].map(t => t.children[8].textContent * 1); return r.length > 0 && r.every((v, i) => !i || r[i - 1] <= v); }), 'Backups Reset: newest first');
    await shot('backups_reset');
    await sel('b-res', rk); let br = await bt(); ok(br.sec.manual === b12.sec.manual && br.sec.automated === b12.sec.automated, 'after Reset the resource view is unchanged');
    await sel('b-period', '6'); let b6 = await bt(); ok(b6.sec.manual === 2, 'manual 6m = 2 (' + b6.sec.manual + ')');
    await sel('b-period', '3'); let b3 = await bt(); ok(b3.sec.manual === 1, 'manual 3m = 1 (' + b3.sec.manual + ')');
    ok(b3.sec.backup < b12.sec.backup, 'AWS Backup points shrink with period (' + b3.sec.backup + ' < ' + b12.sec.backup + ')');
    if (shots) await g.screenshot({path: path.join(shots, 'backups_tab_3m.png'), fullPage: true});
    await csvGo('#b-csv');
    const bc = await g.evaluate(() => window.__csv[window.__csv.length - 1]).then(t => t.replace(/^\ufeff/, '').trim().split('\r\n').map((l, i) => i ? l : l.replace(/"/g, '')));
    ok(bc.length === 1 + b3.sec.manual + b3.sec.automated + b3.sec.backup, 'backups csv rows = 3m view');
    // single view: Backup type filter shows one section; Older than sorts oldest first
    await sel('b-period', '12'); await sel('b-kind', 'automated'); let bk1 = await bt();
    ok(Object.keys(bk1.sec).join() === 'automated', 'single view type filter -> automated only (' + Object.keys(bk1.sec) + ')');
    await sel('b-kind', 'manual'); await sel('b-period', 'all'); let ball = await bt(); ok(ball.sec.manual === 4, 'single view any age: 4 manual (' + ball.sec.manual + ')');
    await sel('b-period', 'o365'); let bo = await bt(); ok(bo.sec.manual === 1, 'single view manual older than 365 = 1 (' + bo.sec.manual + ')');
    await sel('b-kind', ''); await sel('b-period', '12');
    // "All clusters and instances" mode
    const firstOpt = await g.evaluate(() => document.querySelector('#b-res option').value);
    ok(firstOpt === '*all*', 'All option is first in resource dropdown');
    const av = () => g.evaluate(() => {
      const t = document.querySelector('#b-out table[data-sec="all"]'), ths = t ? [...t.querySelectorAll('thead th')].map(x => x.textContent) : [];
      const ix = n => ths.indexOf(n);
      return {sec: [...document.querySelectorAll('#b-out h2:not([data-sec="settings"])')].map(h => h.dataset.sec), cols: ths, sum: document.getElementById('b-sum').textContent,
        rows: t ? [...t.querySelectorAll('tbody tr')].map(tr => { const c = [...tr.children].map(x => x.textContent);
          return {src: c[ix('Source')], usd: c[ix('Est. $/month')], acct: c[ix('Account')], region: c[ix('Region')], res: c[ix('Resource')], kind: c[ix('Backup type')], age: +c[ix('Age (days)')], gb: +c[ix('Size GB')], rule: c[ix('Rule')]}; }) : [],
        filt: [...document.querySelectorAll('.ballf')].map(l => l.style.display !== 'none')}; });
    await sel('b-res', '*all*'); let a12 = await av();
    ok(['Rule', 'Retention', 'Vault'].every(c => a12.cols.includes(c)), 'all types view shows Rule/Retention/Vault');
    ok(a12.sec.length === 1 && a12.sec[0] === 'all', 'all mode shows one combined table (' + a12.sec + ')');
    ok(['Account', 'Region', 'Resource', 'Resource type', 'Backup type', 'Age (days)', 'Rule', 'Created (UTC)', 'Created (IST)'].every(c => a12.cols.includes(c)), 'all mode columns');
    const kinds = new Set(a12.rows.map(r => r.kind)); ok(kinds.has('Manual') && kinds.has('Automated') && kinds.has('AWS Backup'), 'all types combined');
    ok(a12.rows.filter(r => r.kind === 'AWS Backup').every(r => /^(weekly|monthly|yearly|mismatch)$/.test(r.rule)) && a12.rows.some(r => r.rule === 'monthly'), 'AWS Backup rule classified');
    ok(a12.rows.filter(r => r.kind === 'Automated').every(r => r.rule === 'daily'), 'automated rule = daily');
    ok(new RegExp('^' + a12.rows.length + ' backup\\(s\\), [0-9.]+ GB').test(a12.sum), 'count + GB summary (' + a12.sum + ')');
    ok(a12.filt.length === 3 && a12.filt.every(Boolean), 'region/engine/source filters visible in all mode');
    ok(await g.evaluate(() => [...document.querySelectorAll('#b-out table[data-sec="all"] tr.yl')].some(t => /older than the 7d retention|expected 30d/.test(t.title))), 'all mode: yellow rows with reason');
    await g.$eval('#b-q', e => { e.value = 'us-west-2'; e.dispatchEvent(new Event('input')); }); await sleep(50);
    let aq = await av(); ok(aq.rows.length > 0 && aq.rows.every(r => r.region === 'us-west-2'), 'all mode search by region');
    await g.$eval('#b-q', e => { e.value = ''; e.dispatchEvent(new Event('input')); }); await sleep(50);
    await sel('b-kind', 'manual'); let m12 = await av(); ok(m12.rows.length > 0 && m12.rows.every(r => /^Manual/.test(r.kind)), 'all mode type filter manual');
    await sel('b-period', '3'); let m3 = await av(); ok(m3.rows.length < m12.rows.length, 'all mode 3m < 12m');
    await sel('b-period', 'all'); let mall = await av(); ok(mall.rows.length > m12.rows.length && mall.rows.some(r => r.age > 365), 'manual snapshots older than 12 months are kept (' + mall.rows.length + ')');
    await sel('b-period', 'o90'); let o90 = await av();
    ok(o90.rows.length > 0 && o90.rows.every(r => r.age > 90 && /^Manual/.test(r.kind)), 'older than 90 = manual and > 90 days');
    ok(o90.rows.every((r, i, a) => i === 0 || a[i - 1].age >= r.age), 'older than sorts oldest first');
    ok(o90.rows.length === mall.rows.filter(r => r.age > 90).length, 'older than 90 count matches');
    const gbs = Math.round(o90.rows.reduce((t, r) => t + r.gb, 0) * 10) / 10; ok(o90.sum.startsWith(o90.rows.length + ' backup(s), ' + gbs + ' GB'), 'GB total matches rows');
    await sel('b-period', 'o365'); let o365 = await av(); ok(o365.rows.length > 0 && o365.rows.length < o90.rows.length, 'older than 365 narrower');
    // one-click audit preset
    ok(!(await g.$('#b-audit')) && !(await g.$('#b-orphb')), 'old-manual / orphaned buttons removed');
    const bord = await g.evaluate(() => [...document.querySelectorAll('#bk .filters label')].map(l => (l.querySelector('select,input') || {}).id).join());
    ok(bord === 'b-acct,b-region,b-rq,b-engine,b-kind,b-sched,b-period,b-src', 'backups filters in order (' + bord + ')');
    ok(await g.evaluate(() => [...document.querySelectorAll('#b-acct option')].filter(o => o.value).every(o => {
      const a = rbcUnpack(JSON.parse(document.getElementById('data').textContent)).accounts.find(x => x.account === o.value);
      const want = a && a.name ? a.name + ' (' + a.account + ')' : (a && a.profile ? a.account + ' (' + a.profile + ')' : o.value);
      return o.textContent === want;
    })), 'b-acct labels are name (number) / number (profile)');
    // resource search: type narrows the list, Enter selects
    const tgtR = await g.evaluate(() => { const o = [...document.getElementById('b-res').options].filter(x => x.value !== '*all*')[1]; return [o.value, o.textContent.split(' (')[0]]; });
    await g.click('#b-rq'); await sleep(30); const nAll = await g.evaluate(() => document.querySelectorAll('#b-rl li[data-v]').length);
    await g.keyboard.type(tgtR[1]); await sleep(30);
    const nF = await g.evaluate(() => [...document.querySelectorAll('#b-rl li[data-v]')].map(l => l.dataset.v));
    ok(nF.length < nAll && nF.includes(tgtR[0]) && nF[0] === '*all*', 'resource search narrows options (' + nF.length + '/' + nAll + ')');
    const ix = nF.indexOf(tgtR[0]); for (let i = 0; i < ix; i++) await g.keyboard.press('ArrowDown');
    await g.keyboard.press('Enter'); await sleep(50);
    ok(await g.evaluate(k => document.getElementById('b-res').value === k && document.getElementById('b-rl').hidden, tgtR[0]), 'arrows + Enter select the resource');
    await sel('b-res', '*all*'); await sel('b-kind', 'manual'); await sel('b-src', ''); await sel('b-period', 'o90');
    await g.click('#b-reset'); await sleep(50); let ra = await av();
    ok(await g.evaluate(() => document.getElementById('b-res').value === '*all*' && document.getElementById('b-kind').value === '' && document.getElementById('b-period').value === '12'), 'Backups Reset in all mode');
    ok(ra.rows.every((r, i, a) => i === 0 || a[i - 1].age <= r.age), 'Backups Reset restores newest-first order');
    await sel('b-res', '*all*'); await sel('b-kind', 'manual'); await sel('b-src', ''); await sel('b-period', 'o90');
    const reg = o90.rows[0].region; await sel('b-region', reg); let ar = await av();
    ok(ar.rows.length > 0 && ar.rows.every(r => r.region === reg), 'all mode region filter');
    ok(!['Rule', 'Retention', 'Vault'].some(c => ar.cols.includes(c)), 'manual-only view hides empty Rule/Retention/Vault');
    await csvGo('#b-csv');
    const ac = await g.evaluate(() => window.__csv[window.__csv.length - 1]).then(t => t.replace(/^\ufeff/, '').trim().split('\r\n').map((l, i) => i ? l : l.replace(/"/g, '')));
    ok(/^account_id,region,identifier,type,kind,snapshot_or_recovery_point,created_utc,created_ist,age_days,/.test(ac[0]) && ac.length === ar.rows.length + 1 && ac.slice(1).every(l => l.includes(',manual,')), 'all mode csv = filtered table (' + ac.length + ')');
    ok(ac.every(l => l.split(',').length === 18), 'csv keeps all 18 columns in manual-only view');
    await sel('b-region', ''); const accts = [...new Set(o90.rows.map(r => r.acct))];
    const acctId = (accts[0].match(/\((\d{12})\)/) || accts[0].match(/^(\d{12})\b/) || [null, accts[0]])[1];
    await sel('b-acct', acctId); let aa = await av();
    ok(aa.rows.every(r => r.acct === accts[0] || r.acct.includes('(' + accts[0] + ')')), 'all mode account filter');
    ok(await g.evaluate(id => { const a = rbcUnpack(JSON.parse(document.getElementById('data').textContent)).accounts.find(x => x.account === id);
      if (!a || !a.name) return true;
      return [...document.querySelectorAll('#b-out table[data-sec="all"] tbody tr td:first-child')].every(t => t.textContent === a.name + ' (' + id + ')');
    }, accts[0]), 'backups Account column shows name (number)');
    await sel('b-acct', '');
    if (shots) await g.screenshot({path: path.join(shots, 'backups_all_old_manual.png'), fullPage: true});
    await sel('b-kind', ''); await sel('b-period', '12');
    if (shots) await g.screenshot({path: path.join(shots, 'backups_all_types.png'), fullPage: true});
    await sel('b-kind', 'manual');
    if (shots) await g.screenshot({path: path.join(shots, 'backups_all_manual.png'), fullPage: true});
    await sel('b-kind', '');
    await g.evaluate(() => { const a = document.querySelector('#b-out a.go:not([data-c])') || document.querySelector('#b-out a.go'); document.getElementById('b-res').value = a.dataset.k; document.getElementById('b-res').dispatchEvent(new Event('change')); }); await sleep(100); let back = await bt();
    ok(['manual', 'automated', 'backup'].every(k => k in back.sec), 'resource link in all mode opens single view');
    const hid = await g.evaluate(() => [...document.querySelectorAll('.ballf')].every(l => l.style.display === 'none'));
    ok(hid, 'all-mode filters hidden in single view');
    ok(await g.evaluate(() => document.getElementById('b-acct').offsetParent !== null && document.getElementById('b-q').offsetParent !== null), 'Account + search stay visible in single view');
    // orphaned manual snapshots (source cluster / instance not in the same account + region)
    const os = await g.evaluate(() => [document.getElementById('osum').textContent, document.getElementById('b-orph').textContent, rbcUnpack(JSON.parse(document.getElementById('data').textContent)).osum]);
    ok(/^Orphaned manual snapshots: \d+ orphaned snapshots?, [0-9.]+ (GB|TB), ~\$[0-9.]+\/month \(estimate\)/.test(os[0]) && /rough upper estimate/.test(os[0]), 'compliance tab orphan summary (' + os[0].slice(0, 90) + ')');
    ok(os[1].indexOf(os[2].text) >= 0, 'backups tab orphan summary');
    await g.click('#b-orph a.osum-n'); await sleep(50);
    const opre = await g.evaluate(() => ['b-res', 'b-kind', 'b-src', 'b-period'].map(i => document.getElementById(i).value).join());
    ok(opre === '*all*,,ORPHANED,all', 'orphan count link preset (' + opre + ')');
    let orf = await av();
    ok(orf.rows.length === os[2].orphaned && orf.rows.length > 0, 'orphaned view rows = summary count (' + orf.rows.length + ')');
    ok(orf.rows.every(r => r.src === 'Orphaned' && /^\(deleted\) /.test(r.res) && /^\$/.test(r.usd)), 'orphaned rows: Source Orphaned, (deleted) resource, $ estimate');
    ok(orf.rows.some(r => r.res === '(deleted) analytics-aurora'), 'deleted source analytics-aurora is orphaned');
    ok(orf.rows.some(r => r.res === '(deleted) reports-pg' && r.region === 'us-west-2'), 'same-name source in another region (reports-pg us-west-2) is orphaned');
    ok(!orf.rows.some(r => /vendor/.test(r.res)), 'shared / cross-account snapshots not orphaned');
    ok(orf.rows.every((r, i, a) => i === 0 || a[i - 1].age <= r.age), 'orphaned view sorted newest first like other views');
    ok(orf.cols.includes('Est. $/month') && orf.cols.includes('Source'), 'orphan columns');
    await csvGo('#b-csv');
    const oc = await g.evaluate(() => window.__csv[window.__csv.length - 1]).then(t => t.replace(/^\ufeff/, '').trim().split('\r\n').map((l, i) => i ? l : l.replace(/"/g, '')));
    ok(/,source_status,backup_type,schedule$/.test(oc[0]) && oc.length === orf.rows.length + 1 && oc.slice(1).every(l => /,ORPHANED,manual,not_counted$/.test(l) && !/\(deleted\)/.test(l)), 'orphaned csv export: source_status, raw source id');
    if (shots) await g.screenshot({path: path.join(shots, 'backups_orphaned.png'), fullPage: true});
    await sel('b-src', 'SHARED'); let sh = await av();
    ok(sh.rows.length > 0 && sh.rows.every(r => r.src === 'Shared') && sh.rows.some(r => r.kind === 'Manual (shared)'), 'Source status Shared (' + sh.rows.length + ')');
    await sel('b-src', 'EXISTING'); let ex = await av();
    ok(ex.rows.length > 0 && !ex.rows.some(r => /^\((deleted|shared)\)/.test(r.res)), 'Source status Existing has no deleted sources');
    const og = await g.evaluate(() => [...document.querySelectorAll('#b-res optgroup option')].map(o => [o.value, o.textContent]));
    const da = og.filter(o => o[1].startsWith('(deleted) analytics-aurora'))[0];
    ok(!!da, 'deleted source selectable in resource dropdown');
    await sel('b-res', da[0]); let one = await bt();
    ok(one.sec.manual === 1 && /orphaned/.test(await g.evaluate(() => document.getElementById('b-sum').textContent)), 'single view of a deleted source');
    await g.click('.tabs button[data-t="comp"]'); await g.click('#osum a.osum-n'); await sleep(50);
    ok(await g.evaluate(() => document.getElementById('bk').classList.contains('on') && document.getElementById('b-src').value === 'ORPHANED'), 'compliance summary link opens orphaned view');
  }
  // Resource / Role filters: Role matches every engine (Oracle primaries and read replicas included)
  {
    await g.click('.tabs button[data-t="comp"]'); await sleep(50);   // the checks above may leave the Backups tab open
    const ids = () => g.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].map(t => { const a = t.querySelector('a.go'); return a ? a.textContent : t.dataset.k; }).sort().join());
    const want = f => DD.rows.filter(f).map(r => r.identifier).sort().join();
    const engines = [...new Set(DD.rows.filter(r => /^oracle/.test(r.engine)).map(r => r.engine))];
    for (const eng of engines) {
      if (DD.rows.some(r => r.engine === eng && r.global_role === 'replica')) {
        await sel('f-engine', eng); await sel('f-role', 'replica');
        const got = await ids(); ok(got === want(r => r.engine === eng && r.global_role === 'replica') && got.length > 0, 'Engine ' + eng + ' + Role Replica = only ' + eng + ' read replicas (' + got + ')');
      }
      if (DD.rows.some(r => r.engine === eng && r.global_role === 'primary')) {
        await sel('f-engine', eng); await sel('f-role', 'primary');
        const got = await ids(); ok(got === want(r => r.engine === eng && r.global_role === 'primary') && got.length > 0, 'Engine ' + eng + ' + Role Primary = only ' + eng + ' primaries (' + got + ')');
      }
      await g.click('#f-reset'); await sleep(50);
    }
    if (DD.rows.some(r => r.global_role === 'secondary')) {
      await sel('f-role', 'secondary');
      const got = await ids(); ok(got === want(r => r.global_role === 'secondary'), 'Role Secondary = only Aurora global secondaries (' + got + ')');
      await g.click('#f-reset'); await sleep(50);
    }
    if (DD.rows.some(r => r.global_role === 'replica')) {
      await sel('f-role', 'replica');
      const got = await ids(); ok(got === want(r => r.global_role === 'replica'), 'Role Replica = every read replica (' + got + ')');
      await g.click('#f-reset'); await sleep(50);
    }
    for (const ty of [...new Set(DD.rows.map(r => r.type))]) {
      await sel('f-type', ty);
      const got = await ids(); ok(got === want(r => r.type === ty) && got.length > 0, 'Resource ' + ty + ' (' + got + ')');
      await g.click('#f-reset'); await sleep(50);
    }
    s = await st(); ok(s.rows === all, 'reset after Resource / Role checks');
  }
  // v1.4.0: compliance % card (not yet due left out), per-region table right under the filters, search, new Show options, yellow tags
  ok(errs.length === 0, 'no JS errors: ' + errs.join(' | ')); ok(net.length === 0, 'no network: ' + net.join(' '));
  await b.close();
  console.log(JSON.stringify({checks: n, fails})); process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(JSON.stringify({checks: n, fails: fails.concat(String(e.stack || e))})); process.exit(1); });
