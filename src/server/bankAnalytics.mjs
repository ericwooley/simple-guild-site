import { formatCopper } from './itemPrices.mjs';

const DAY_MS = 86400 * 1000;

function toUtcDayKey(isoOrMs) {
  const ms = typeof isoOrMs === 'number' ? isoOrMs : Date.parse(isoOrMs || '');
  if (!Number.isFinite(ms) || ms <= 0) return null;
  return new Date(ms).toISOString().slice(0, 10);
}

export function formatRelativeAge(isoOrMs, nowMs = Date.now()) {
  const ms = typeof isoOrMs === 'number' ? isoOrMs : Date.parse(isoOrMs || '');
  if (!Number.isFinite(ms) || ms <= 0) return 'Unknown';
  const diffMs = Math.max(0, nowMs - ms);
  const mins = Math.floor(diffMs / 60000);
  if (mins < 60) return mins <= 1 ? 'Just now' : `${mins}m`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours}h`;
  const days = Math.floor(hours / 24);
  if (days < 30) return `${days}d`;
  const months = Math.floor(days / 30);
  return `${months}mo`;
}

export function buildBankAnalytics({
  bank = [],
  bankTransactions = [],
  bankCashCopper = null,
  cashSources = [],
  valueSnapshots = [],
  ahObservedAt = null,
  nowMs = Date.now(),
} = {}) {
  // 1. Current item value & category breakdown
  let itemValueCopper = 0;
  let ahItemValueCopper = 0;
  let ahPricedUnique = 0;
  let vendorValueCopper = 0;
  let totalUnits = 0;
  const categoryTotals = new Map();

  for (const item of bank) {
    const qty = Math.max(0, Number(item.count) || 0);
    const unitAh = Number(item.ahPriceCopper ?? 0) || 0;
    const unitVendor = Number(item.vendorPriceCopper ?? 0) || 0;
    const unitMarket = unitAh > 0 ? unitAh : unitVendor;
    const stackMarket = qty * unitMarket;
    const stackVendor = qty * unitVendor;
    itemValueCopper += stackMarket;
    if (unitAh > 0) {
      ahItemValueCopper += qty * unitAh;
      ahPricedUnique += 1;
    }
    vendorValueCopper += stackVendor;
    totalUnits += qty;

    const cat = item.itemClass || 'Other';
    const prev = categoryTotals.get(cat) ?? { label: cat, copper: 0, units: 0, unique: 0 };
    prev.copper += stackMarket;
    prev.units += qty;
    prev.unique += 1;
    categoryTotals.set(cat, prev);
  }

  // 2. Cash gold (prefer direct synced GetMoney/GetGuildBankMoney; fall back to net cash ledger)
  let ledgerCashCopper = 0;
  for (const tx of bankTransactions) {
    const mc = Number(tx.moneyCopper ?? 0) || 0;
    if (tx.txType === 'money-deposit') ledgerCashCopper += mc;
    else if (tx.txType === 'money-withdraw') ledgerCashCopper -= mc;
  }
  const hasDirectCash = bankCashCopper !== null && bankCashCopper !== undefined && Number.isFinite(Number(bankCashCopper));
  const cashCopper = hasDirectCash ? Math.max(0, Number(bankCashCopper)) : Math.max(0, ledgerCashCopper);
  const totalValueCopper = cashCopper + itemValueCopper;

  const categories = [...categoryTotals.values()]
    .sort((a, b) => b.copper - a.copper || b.units - a.units || a.label.localeCompare(b.label))
    .slice(0, 8)
    .map(c => ({
      ...c,
      formatted: formatCopper(c.copper),
      pct: itemValueCopper > 0 ? Math.round((c.copper / itemValueCopper) * 100) : 0,
    }));

  // 3. Daily donation vs withdrawal series & cumulative net flow
  const dailyMap = new Map();
  const sortedTxs = [...bankTransactions]
    .filter(tx => tx && tx.txType !== 'mailed' && tx.txType !== 'requested' && tx.txType !== 'cancelled' && tx.txType !== 'reopened')
    .sort((a, b) => (Date.parse(a.occurredAt || '') || 0) - (Date.parse(b.occurredAt || '') || 0));

  for (const tx of sortedTxs) {
    const day = toUtcDayKey(tx.occurredAt);
    if (!day) continue;
    const bucket = dailyMap.get(day) ?? { day, donatedCopper: 0, withdrawnCopper: 0, donationCount: 0, withdrawCount: 0 };
    const val = tx.txType === 'money-deposit' || tx.txType === 'money-withdraw'
      ? (Number(tx.moneyCopper ?? 0) || 0)
      : (Number(tx.totalVendorCopper ?? 0) || 0);
    if (tx.isDonation || tx.txType === 'deposit' || tx.txType === 'money-deposit') {
      bucket.donatedCopper += val;
      bucket.donationCount += 1;
    } else if (tx.txType === 'withdraw' || tx.txType === 'money-withdraw' || tx.txType === 'handed') {
      bucket.withdrawnCopper += val;
      bucket.withdrawCount += 1;
    }
    dailyMap.set(day, bucket);
  }

  let runningDonated = 0;
  let runningNet = 0;
  const dailySeries = [...dailyMap.values()]
    .sort((a, b) => a.day.localeCompare(b.day))
    .map(d => {
      runningDonated += d.donatedCopper;
      runningNet += d.donatedCopper - d.withdrawnCopper;
      return {
        ...d,
        cumulativeDonatedCopper: runningDonated,
        cumulativeNetCopper: runningNet,
        donatedFormatted: formatCopper(d.donatedCopper),
        withdrawnFormatted: formatCopper(d.withdrawnCopper),
        cumulativeFormatted: formatCopper(runningDonated),
      };
    });

  // 4. Historical treasury value snapshots (plus live current point)
  const snapshotSeries = (valueSnapshots || [])
    .map(s => ({
      recordedAt: s.recordedAt,
      day: toUtcDayKey(s.recordedAt) || '',
      cashCopper: Number(s.cashCopper ?? 0) || 0,
      itemValueCopper: Number(s.itemValueCopper ?? 0) || 0,
      totalCopper: (Number(s.cashCopper ?? 0) || 0) + (Number(s.itemValueCopper ?? 0) || 0),
    }))
    .filter(s => s.recordedAt);

  if (totalValueCopper > 0) {
    const last = snapshotSeries[snapshotSeries.length - 1];
    const lastMs = last ? (Date.parse(last.recordedAt) || 0) : 0;
    if (!last || nowMs - lastMs > 30 * 60 * 1000 || last.totalCopper !== totalValueCopper) {
      snapshotSeries.push({
        recordedAt: new Date(nowMs).toISOString(),
        day: toUtcDayKey(nowMs) || '',
        cashCopper,
        itemValueCopper,
        totalCopper: totalValueCopper,
      });
    }
  }

  // 5. Item age buckets (how long items have been in the bank)
  const ageBuckets = [
    { key: '24h', label: '< 24h', count: 0, copper: 0 },
    { key: '7d', label: '1–7 days', count: 0, copper: 0 },
    { key: '30d', label: '7–30 days', count: 0, copper: 0 },
    { key: '30d+', label: '30+ days', count: 0, copper: 0 },
  ];
  for (const item of bank) {
    const ts = Date.parse(item.inBankSince || item.donatedAt || '') || 0;
    if (!ts) continue;
    const ageDays = Math.max(0, (nowMs - ts) / DAY_MS);
    const stackVal = (Number(item.count) || 0) * (Number(item.ahPriceCopper ?? item.vendorPriceCopper ?? 0) || 0);
    const bucket = ageDays < 1 ? ageBuckets[0] : ageDays < 7 ? ageBuckets[1] : ageDays < 30 ? ageBuckets[2] : ageBuckets[3];
    bucket.count += 1;
    bucket.copper += stackVal;
  }

  return {
    summary: {
      cashCopper,
      cashFormatted: formatCopper(cashCopper),
      cashEstimated: !hasDirectCash,
      hasCashData: hasDirectCash || cashCopper > 0,
      cashSources: (cashSources || []).filter(s => s && Number(s.copper) > 0),
      itemValueCopper,
      itemValueFormatted: formatCopper(itemValueCopper),
      ahItemValueCopper,
      ahPricedUnique,
      ahObservedAt: ahObservedAt || null,
      vendorValueCopper,
      vendorValueFormatted: formatCopper(vendorValueCopper),
      totalValueCopper,
      totalValueFormatted: formatCopper(totalValueCopper),
      totalUnits,
      uniqueItems: bank.length,
    },
    categories,
    dailySeries: dailySeries.slice(-30),
    snapshotSeries: snapshotSeries.slice(-60),
    ageBuckets: ageBuckets.map(b => ({ ...b, formatted: formatCopper(b.copper) })),
  };
}
