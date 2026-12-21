// Headless check: HTML Issue filter "Due" leaves out only servers with an active exception covering all backups (all-only rule);
// servers with an active typed exception (weekly, monthly, ...) still appear.
// Usage: node browser_due_exc.js <report.html> <case>  -> prints the visible identifiers; exit 1 on failure.
const p = require('puppeteer-core'); const path = require('path'); const fs = require('fs');
const WANT = {
  base: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],
  all: ['duemonthly-pg', 'dueweekly-pg'],
  weekly: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],   // typed exception: still listed
  monthly: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],  // typed exception: still listed
  wm: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],       // typed weekly,monthly exception: still listed
  daily: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],
  expired: ['dueboth-pg', 'duemonthly-pg', 'dueweekly-pg'],
};
(async () => {
  const c = process.argv[3]; const fails = [];
  const b = await p.launch({executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--no-sandbox']});
  try {
    const g = await b.newPage();
    g.on('pageerror', e => fails.push('page error ' + e.message));
    await g.goto('file://' + path.resolve(process.argv[2]), {waitUntil: 'load'});
    await g.select('#f-show', 'due'); await new Promise(r => setTimeout(r, 150));
    const ids = await g.evaluate(() => [...document.querySelectorAll('#main tbody tr.res')].map(t => { const a = t.querySelector('a.go'); return a ? a.textContent.trim() : t.dataset.k; }).sort());
    const want = WANT[c].slice().sort();
    if (ids.join() !== want.join()) fails.push('Due filter shows [' + ids + '], expected [' + want + ']');
    if (c !== 'base') {   // raw cells stay visible: dueboth-pg still shows DUE in Latest weekly / monthly
      const raw = await g.evaluate(() => { const D = rbcUnpack(JSON.parse(document.getElementById('data').textContent));
        const r = D.rows.find(x => x.identifier === 'dueboth-pg'); return r.latest_weekly.st + '/' + r.latest_monthly.st; });
      if (raw !== 'DUE/DUE') fails.push('raw latest weekly/monthly of dueboth-pg = ' + raw);
      await g.click('#f-reset'); await new Promise(r => setTimeout(r, 150));
      const cells = await g.evaluate(() => { const tr = [...document.querySelectorAll('#main tbody tr.res')].find(t => /dueboth-pg/.test(t.textContent));
        return tr ? [...tr.querySelectorAll('td')].map(td => td.textContent.trim()).filter(x => x === 'DUE').length : -1; });
      if (cells !== 2) fails.push('dueboth-pg row shows ' + cells + ' DUE cells, expected 2');
    }
    console.log('[' + ids + ']' + (fails.length ? ' FAIL: ' + fails.join('; ') : ''));
  } finally { await b.close(); }
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log('error ' + e.message); process.exit(1); });
