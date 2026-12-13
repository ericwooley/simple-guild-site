import test from 'node:test';
import assert from 'node:assert/strict';
import { buildBankAnalytics, formatRelativeAge } from '../src/server/bankAnalytics.mjs';

test('formatRelativeAge formats minutes, hours, days, and months cleanly', () => {
  const now = Date.parse('2026-11-28T20:00:00Z');
  assert.equal(formatRelativeAge(now - 30 * 1000, now), 'Just now');
  assert.equal(formatRelativeAge(now - 45 * 60 * 1000, now), '45m');
  assert.equal(formatRelativeAge(now - 5 * 3600 * 1000, now), '5h');
  assert.equal(formatRelativeAge(now - 12 * 86400 * 1000, now), '12d');
  assert.equal(formatRelativeAge(now - 65 * 86400 * 1000, now), '2mo');
});

test('buildBankAnalytics computes treasury totals, category breakdown, daily series, and age buckets', () => {
  const now = Date.parse('2026-11-28T20:00:00Z');
  const bank = [
    { itemKey: '1:0:0', name: 'Linen Cloth', count: 20, itemClass: 'Trade Goods', ahPriceCopper: 500, vendorPriceCopper: 13, inBankSince: '2026-11-28T10:00:00Z' },
    { itemKey: '2:0:0', name: 'Steel Helm', count: 1, itemClass: 'Armor', ahPriceCopper: null, vendorPriceCopper: 5000, inBankSince: '2026-11-10T10:00:00Z' },
  ];
  const txs = [
    { txType: 'money-deposit', isDonation: true, moneyCopper: 25000, totalVendorCopper: 25000, occurredAt: '2026-11-27T12:00:00Z' },
    { txType: 'deposit', isDonation: true, moneyCopper: 0, totalVendorCopper: 10000, occurredAt: '2026-11-28T10:00:00Z' },
    { txType: 'withdraw', isDonation: false, moneyCopper: 0, totalVendorCopper: 3000, occurredAt: '2026-11-28T12:00:00Z' },
  ];

  const ahObservedAt = '2026-11-28T18:00:00Z';
  const analytics = buildBankAnalytics({ bank, bankTransactions: txs, ahObservedAt, nowMs: now });
  assert.equal(analytics.summary.cashCopper, 25000);
  assert.equal(analytics.summary.cashEstimated, true);
  assert.equal(analytics.summary.itemValueCopper, 15000);
  assert.equal(analytics.summary.ahItemValueCopper, 10000);
  assert.equal(analytics.summary.ahPricedUnique, 1);
  assert.equal(analytics.summary.ahObservedAt, ahObservedAt);
  assert.equal(analytics.summary.totalValueCopper, 40000);
  assert.equal(analytics.summary.totalUnits, 21);
  assert.equal(analytics.categories.length, 2);
  assert.equal(analytics.categories[0].label, 'Trade Goods');
  assert.equal(analytics.categories[0].copper, 10000);
  assert.equal(analytics.dailySeries.length, 2);
  assert.equal(analytics.dailySeries[1].cumulativeDonatedCopper, 35000);
  assert.equal(analytics.dailySeries[1].cumulativeNetCopper, 32000);
  assert.equal(analytics.ageBuckets[0].count, 1); // < 24h
  assert.equal(analytics.ageBuckets[2].count, 1); // 7-30 days
});
