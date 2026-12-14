import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DAY_MS,
  HOUR_MS,
  annotateBankLiquidation,
  buildExpiredCopyText,
  classifyBankItemLiquidation,
  compareLiquidationUrgency,
  defaultSoonWindowHours,
  formatLiquidationDelta,
  formatSoonWindowLabel,
  normalizeLiquidationDays,
  normalizeSoonWindowHours,
} from '../src/server/bankLiquidation.mjs';

test('normalizeLiquidationDays and soon window helpers handle defaults and edge values', () => {
  assert.equal(normalizeLiquidationDays(undefined), 7);
  assert.equal(normalizeLiquidationDays(0), 7);
  assert.equal(normalizeLiquidationDays(-5), 7);
  assert.equal(normalizeLiquidationDays(500), 7);
  assert.equal(normalizeLiquidationDays(14), 14);
  assert.equal(normalizeLiquidationDays('10'), 10);

  assert.equal(defaultSoonWindowHours(7), 48);
  assert.equal(defaultSoonWindowHours(3), 48);
  assert.equal(defaultSoonWindowHours(2), 24);
  assert.equal(defaultSoonWindowHours(1), 12);

  assert.equal(normalizeSoonWindowHours('', 7), 48);
  assert.equal(normalizeSoonWindowHours('24', 7), 24);
  assert.equal(normalizeSoonWindowHours('72', 7), 72);
  assert.equal(normalizeSoonWindowHours('999', 7), 48);
  assert.equal(normalizeSoonWindowHours('12', 1), 12);

  assert.equal(formatSoonWindowLabel(12), '12 hours');
  assert.equal(formatSoonWindowLabel(24), '24 hours');
  assert.equal(formatSoonWindowLabel(48), '48 hours');
  assert.equal(formatSoonWindowLabel(72), '3 days');
  assert.equal(formatSoonWindowLabel(168), '7 days');
});

test('formatLiquidationDelta formats sub-hour, hours, days+hours, days, and months cleanly', () => {
  assert.equal(formatLiquidationDelta(15 * 60 * 1000), '< 1h');
  assert.equal(formatLiquidationDelta(5 * HOUR_MS), '5h');
  assert.equal(formatLiquidationDelta(24 * HOUR_MS), '1d');
  assert.equal(formatLiquidationDelta(30 * HOUR_MS), '1d 6h');
  assert.equal(formatLiquidationDelta(5 * DAY_MS), '5d');
  assert.equal(formatLiquidationDelta(65 * DAY_MS), '2mo');
});

test('classifyBankItemLiquidation classifies expired, expiring-soon, active, excluded, and unknown items at exact boundaries', () => {
  const nowMs = Date.parse('2026-12-13T12:00:00Z');
  const excludedSet = new Set([2592]);

  // Exactly at 7d threshold -> expired (matches activityHighlights.mjs >= thresholdMs)
  const atThreshold = classifyBankItemLiquidation(
    { itemId: 1001, name: 'Iron Helm', inBankSince: new Date(nowMs - 7 * DAY_MS).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(atThreshold.status, 'expired');
  assert.equal(atThreshold.shortBadge, 'Expired');
  assert.equal(atThreshold.remainingMs, 0);
  assert.equal(atThreshold.overdueMs, 0);
  assert.equal(atThreshold.statusLabel, 'Expired · just expired');
  assert.equal(atThreshold.expiresAt, '2026-12-13T12:00:00.000Z');

  // 3 days overdue -> expired
  const overdue = classifyBankItemLiquidation(
    { itemId: 1002, name: 'Old Sword', inBankSince: new Date(nowMs - 10 * DAY_MS).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(overdue.status, 'expired');
  assert.equal(overdue.ageDays, 10);
  assert.equal(overdue.statusLabel, 'Expired · 3d overdue');

  // 1ms before 7d threshold -> expiring-soon
  const almostExpired = classifyBankItemLiquidation(
    { itemId: 1003, name: 'Almost Done', inBankSince: new Date(nowMs - (7 * DAY_MS - 1)).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(almostExpired.status, 'expiring-soon');
  assert.equal(almostExpired.shortBadge, 'Expiring soon');
  assert.equal(almostExpired.statusLabel, 'Expires in < 1h');

  // Exactly 48h remaining (in bank 5d of 7d) -> expiring-soon
  const edgeSoon = classifyBankItemLiquidation(
    { itemId: 1004, name: 'Edge Soon', inBankSince: new Date(nowMs - 5 * DAY_MS).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(edgeSoon.status, 'expiring-soon');
  assert.equal(edgeSoon.statusLabel, 'Expires in 2d');

  // 48h + 1ms remaining -> active
  const fresh = classifyBankItemLiquidation(
    { itemId: 1005, name: 'Fresh Boots', inBankSince: new Date(nowMs - (5 * DAY_MS - 1)).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(fresh.status, 'active');
  assert.equal(fresh.shortBadge, null);

  // Excluded item (even if 30d old) -> excluded
  const excluded = classifyBankItemLiquidation(
    { itemId: 2592, name: 'Wool Cloth', inBankSince: new Date(nowMs - 30 * DAY_MS).toISOString() },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(excluded.status, 'excluded');
  assert.equal(excluded.excluded, true);
  assert.equal(excluded.shortBadge, 'Keep');
  assert.equal(excluded.statusLabel, 'Excluded (keep)');

  // Missing or invalid timestamp -> unknown
  const unknown = classifyBankItemLiquidation(
    { itemId: 1006, name: 'Mystery Box', inBankSince: null },
    { liquidationDays: 7, excludedSet, soonWindowHours: 48, nowMs }
  );
  assert.equal(unknown.status, 'unknown');
  assert.equal(unknown.expiresAt, null);
  assert.equal(unknown.statusLabel, 'Unknown age');
});

test('annotateBankLiquidation aggregates counts, unit totals, values, and urgency sort order', () => {
  const nowMs = Date.parse('2026-12-13T12:00:00Z');
  const bank = [
    {
      itemKey: '1:0:0',
      itemId: 1,
      name: 'Fresh Potion',
      count: 10,
      ahPriceCopper: 200,
      vendorPriceCopper: 50,
      stackValueCopper: 2000,
      inBankSince: new Date(nowMs - 1 * DAY_MS).toISOString(),
    },
    {
      itemKey: '2:0:0',
      itemId: 2,
      name: 'Soon Ring',
      count: 1,
      ahPriceCopper: 50000,
      vendorPriceCopper: 1000,
      stackValueCopper: 50000,
      inBankSince: new Date(nowMs - (6 * DAY_MS + 12 * HOUR_MS)).toISOString(),
    },
    {
      itemKey: '3:0:0',
      itemId: 3,
      name: 'Older Expired Shield',
      count: 2,
      ahPriceCopper: 15000,
      vendorPriceCopper: 2000,
      stackValueCopper: 30000,
      inBankSince: new Date(nowMs - 12 * DAY_MS).toISOString(),
    },
    {
      itemKey: '4:0:0',
      itemId: 4,
      name: 'Newer Expired Mace',
      count: 1,
      ahPriceCopper: null,
      vendorPriceCopper: 4000,
      stackValueCopper: 4000,
      inBankSince: new Date(nowMs - 8 * DAY_MS).toISOString(),
    },
    {
      itemKey: '5:0:0',
      itemId: 5,
      name: 'Kept Dust',
      count: 20,
      ahPriceCopper: 1000,
      vendorPriceCopper: 100,
      stackValueCopper: 20000,
      inBankSince: new Date(nowMs - 40 * DAY_MS).toISOString(),
    },
    {
      itemKey: '6:0:0',
      itemId: 6,
      name: 'Undated Relic',
      count: 1,
      inBankSince: null,
    },
  ];

  const report = annotateBankLiquidation(bank, {
    liquidationDays: 7,
    excludedItemIds: [5],
    soonWindowHours: 48,
    nowMs,
  });

  assert.equal(report.thresholdDays, 7);
  assert.equal(report.soonWindowHours, 48);
  assert.equal(report.excludedCount, 1);
  assert.deepEqual(report.counts, {
    expired: 2,
    expiringSoon: 1,
    actionable: 3,
    active: 1,
    excluded: 1,
    unknown: 1,
    total: 6,
  });
  assert.equal(report.totals.expiredUnits, 3);
  assert.equal(report.totals.expiredCopper, 34000);
  assert.equal(report.totals.soonUnits, 1);
  assert.equal(report.totals.soonCopper, 50000);
  assert.equal(report.totals.actionableUnits, 4);
  assert.equal(report.totals.actionableCopper, 84000);

  const sortedNames = [...report.items].sort(compareLiquidationUrgency).map(i => i.name);
  assert.deepEqual(sortedNames, [
    'Older Expired Shield',
    'Newer Expired Mace',
    'Soon Ring',
    'Fresh Potion',
    'Undated Relic',
    'Kept Dust',
  ]);
});

test('buildExpiredCopyText formats expired items with counts, banks, and age', () => {
  const nowMs = Date.parse('2026-12-13T12:00:00Z');
  const report = annotateBankLiquidation(
    [
      {
        itemId: 10,
        name: 'Wicked Dagger',
        count: 1,
        banks: [{ name: 'Linda', sourceLabel: 'Bank character · Linda', count: 1 }],
        inBankSince: new Date(nowMs - 9 * DAY_MS).toISOString(),
      },
      {
        itemId: 11,
        name: 'Heavy Leather',
        count: 15,
        banks: [{ name: 'Tab 1', sourceLabel: 'Guild bank · Mats', count: 15 }],
        inBankSince: new Date(nowMs - 14 * DAY_MS).toISOString(),
      },
      {
        itemId: 12,
        name: 'Fresh Herb',
        count: 5,
        banks: [{ name: 'Tab 1', sourceLabel: 'Guild bank · Mats', count: 5 }],
        inBankSince: new Date(nowMs - 1 * DAY_MS).toISOString(),
      },
    ],
    { liquidationDays: 7, nowMs }
  );

  const text = buildExpiredCopyText(report.items, 7);
  assert.match(text, /^Expired guild bank items \(7d\+ threshold, 2\):/);
  assert.ok(text.includes('- Heavy Leather ×15 [Guild bank · Mats (15)] — 14d in bank'));
  assert.ok(text.includes('- Wicked Dagger [Bank character · Linda (1)] — 9d in bank'));
  assert.ok(!text.includes('Fresh Herb'));
  assert.ok(text.indexOf('Heavy Leather') < text.indexOf('Wicked Dagger'));
  assert.equal(buildExpiredCopyText([], 7), '');
});
