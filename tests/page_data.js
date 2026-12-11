// Page data of a backup compliance HTML report, decoded with the page's own rbcUnpack (packed since v1.9.0; older
// reports hold plain JSON and come back unchanged). Usage: node page_data.js REPORT.html -> the data as JSON on stdout.
// require('./page_data').pageData(htmlText) returns the object.
const fs = require('fs');
const pageData = html => {
  const m = html.match(/<script id="data" type="application\/json">([\s\S]*?)<\/script>/);
  if (!m) throw new Error('no page data');
  const P = JSON.parse(m[1]), i = html.indexOf('function rbcUnpack(P) {');
  if (i < 0) return P;   // older page: plain data
  const j = html.indexOf('\n(function () {', i);
  return new Function(html.slice(i, j) + '\nreturn rbcUnpack;')()(P);
};
module.exports = {pageData};
if (require.main === module) process.stdout.write(JSON.stringify(pageData(fs.readFileSync(process.argv[2], 'utf8'))));
