// Aggregates repeated battery runs into median and range (min to max) per load level.
// Usage: node loadtests/aggregate.js lat-before lat-after
const fs = require('fs');
const path = require('path');
const dir = path.join(__dirname, '..', 'results');

const cols = ['achieved_rate', 'dropped', 'add_p50', 'add_p95', 'add_p99', 'basket_p50', 'basket_p95', 'basket_p99', 'sql_cpu_pct', 'web_cpu_pct', 'home_p95'];
const median = a => { const s = [...a].sort((x, y) => x - y); const m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };

for (const prefix of process.argv.slice(2)) {
  const files = fs.readdirSync(dir).filter(f => new RegExp(`^battery-${prefix}-r\\d+\\.csv$`).test(f));
  const byRate = {};
  for (const f of files) {
    const [head, ...rows] = fs.readFileSync(path.join(dir, f), 'utf8').trim().split(/\r?\n/);
    const h = head.split(',');
    for (const row of rows) {
      const v = Object.fromEntries(row.split(',').map((x, i) => [h[i], Number(x)]));
      (byRate[v.rate] ??= []).push(v);
    }
  }
  console.log(`\n## ${prefix} (${files.length} runs)`);
  console.log(['rate', ...cols.map(c => `${c} med [min-max]`)].join(' | '));
  for (const rate of Object.keys(byRate).map(Number).sort((a, b) => a - b)) {
    const runs = byRate[rate];
    const cells = cols.map(c => {
      const xs = runs.map(r => r[c]).filter(x => !Number.isNaN(x));
      if (!xs.length) return '-';
      return `${median(xs)} [${Math.min(...xs)}-${Math.max(...xs)}]`;
    });
    console.log([rate, ...cells].join(' | '));
  }
}
