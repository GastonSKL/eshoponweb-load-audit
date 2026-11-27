// Shopper journey against the eShopOnWeb web app.
// Each iteration is a new anonymous visitor: browse the catalog, and sometimes add a product
// to the basket and view the basket. This is the traffic that touches Baskets.BuyerId.
//
// Usage:
//   k6 run -e PROFILE=smoke loadtests/shop.js
//   k6 run -e PROFILE=steps loadtests/shop.js          (rate steps to find the breaking point)
//   k6 run -e PROFILE=constant -e RATE=20 -e DUR=2m loadtests/shop.js
//   k6 run -e PROFILE=browse ...                       (browse only, no basket)
import http from 'k6/http';
import { check, group } from 'k6';
import { Trend } from 'k6/metrics';

const BASE = __ENV.BASE || 'http://localhost:5106';
const PROFILE = __ENV.PROFILE || 'smoke';
const ADD_RATIO = Number(__ENV.ADD_RATIO ?? (PROFILE === 'browse' ? 0 : 0.3));
const PAGES = Number(__ENV.PAGES || 50);

const tHome = new Trend('t_home', true);
const tAdd = new Trend('t_add_to_basket', true);
const tBasket = new Trend('t_basket', true);

const profiles = {
  smoke: { executor: 'constant-vus', vus: 1, duration: '30s' },
  steps: {
    executor: 'ramping-arrival-rate', startRate: 5, timeUnit: '1s',
    preAllocatedVUs: 50, maxVUs: 400,
    stages: [
      { target: 5, duration: '30s' }, { target: 5, duration: '1m' },
      { target: 10, duration: '15s' }, { target: 10, duration: '1m' },
      { target: 20, duration: '15s' }, { target: 20, duration: '1m' },
      { target: 40, duration: '15s' }, { target: 40, duration: '1m' },
      { target: 80, duration: '15s' }, { target: 80, duration: '1m' },
    ],
  },
  constant: {
    executor: 'constant-arrival-rate', rate: Number(__ENV.RATE || 20), timeUnit: '1s',
    duration: __ENV.DUR || '2m', preAllocatedVUs: 50, maxVUs: 400,
  },
};
profiles.browse = PROFILE === 'browse' ? profiles[__ENV.BASE_PROFILE || 'constant'] : undefined;

export const options = {
  scenarios: { shop: profiles[PROFILE] },
  summaryTrendStats: ['avg', 'p(50)', 'p(90)', 'p(95)', 'p(99)', 'max'],
  thresholds: { http_req_failed: ['rate<0.01'] },
};

const rnd = n => Math.floor(Math.random() * n);

export default function () {
  http.cookieJar().clear(BASE);

  const page = rnd(PAGES);
  const home = http.get(`${BASE}/?pageId=${page}`, { tags: { name: 'home' } });
  tHome.add(home.timings.duration);
  check(home, { 'home 200': r => r.status === 200 });

  if (Math.random() >= ADD_RATIO || home.status !== 200) return;

  group('add to basket', () => {
    const token = home.html().find('input[name="__RequestVerificationToken"]').first().attr('value');
    const ids = home.html().find('input[name="id"]').toArray().map(e => e.attr('value'));
    if (!token || ids.length === 0) return;

    const add = http.post(`${BASE}/Basket`, {
      id: ids[rnd(ids.length)], __RequestVerificationToken: token,
    }, { tags: { name: 'add_to_basket' }, redirects: 0 });
    tAdd.add(add.timings.duration);
    check(add, { 'add 302': r => r.status === 302 });

    const basket = http.get(`${BASE}/Basket`, { tags: { name: 'basket' } });
    tBasket.add(basket.timings.duration);
    check(basket, { 'basket 200': r => r.status === 200 });
  });
}

export function handleSummary(data) {
  const out = __ENV.OUT;
  const res = { stdout: textSummary(data) };
  if (out) res[out] = JSON.stringify(data, null, 2);
  return res;
}

function textSummary(data) {
  const m = data.metrics;
  const line = (k) => m[k] ? `${k.padEnd(18)} p50=${fmt(m[k].values['p(50)'])} p95=${fmt(m[k].values['p(95)'])} p99=${fmt(m[k].values['p(99)'])} n=${m[k].values.count ?? ''}` : '';
  return [
    `profile=${PROFILE} iterations=${m.iterations?.values.count} rate=${m.iterations?.values.rate.toFixed(1)}/s`,
    `http_req_failed=${(m.http_req_failed.values.rate * 100).toFixed(2)}%  dropped_iterations=${m.dropped_iterations?.values.count ?? 0}`,
    line('t_home'), line('t_add_to_basket'), line('t_basket'), line('http_req_duration'), '',
  ].join('\n');
}
const fmt = v => v === undefined ? '-' : `${v.toFixed(0)}ms`;
