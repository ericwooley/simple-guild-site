import { formatCopper } from './itemPrices.mjs';

export const DAY_MS = 86400 * 1000;
export const HOUR_MS = 3600 * 1000;

export const SOON_WINDOW_OPTIONS = [
  { hours: 12, label: '12 hours' },
  { hours: 24, label: '24 hours' },
  { hours: 48, label: '48 hours' },
  { hours: 72, label: '3 days' },
  { hours: 168, label: '7 days' },
];

export function normalizeLiquidationDays(value, fallback = 7) {
  const n = Math.floor(Number(value));
  return Number.isSafeInteger(n) && n >= 1 && n <= 365 ? n : fallback;
}

export function defaultSoonWindowHours(liquidationDays = 7) {
  const days = normalizeLiquidationDays(liquidationDays);
  if (days <= 1) return 12;
  if (days === 2) return 24;
  return 48;
}

export function normalizeSoonWindowHours(value, liquidationDays = 7) {
  const allowed = new Set(SOON_WINDOW_OPTIONS.map(o => o.hours));
  const n = Math.floor(Number(value));
  if (Number.isSafeInteger(n) && allowed.has(n)) return n;
  return defaultSoonWindowHours(liquidationDays);
}

export function formatSoonWindowLabel(hours) {
  const match = SOON_WINDOW_OPTIONS.find(o => o.hours === hours);
  if (match) return match.label;
  if (hours >= 24 && hours % 24 === 0) {
    const d = hours / 24;
    return `${d} ${d === 1 ? 'day' : 'days'}`;
  }
  return `${hours} ${hours === 1 ? 'hour' : 'hours'}`;
}

export function formatLiquidationDelta(ms) {
  const absMs = Math.max(0, Number(ms) || 0);
  const totalHours = Math.floor(absMs / HOUR_MS);
  if (totalHours < 1) return '< 1h';
  if (totalHours < 24) return `${totalHours}h`;
  const days = Math.floor(totalHours / 24);
  const remHours = totalHours % 24;
  if (days < 3) return remHours > 0 ? `${days}d ${remHours}h` : `${days}d`;
  if (days < 60) return `${days}d`;
  const months = Math.floor(days / 30);
  return `${months}mo`;
}

export function classifyBankItemLiquidation(
  item,
  {
    liquidationDays = 7,
    excludedSet = new Set(),
    soonWindowHours = null,
    nowMs = Date.now(),
  } = {}
) {
  const thresholdDays = normalizeLiquidationDays(liquidationDays);
  const thresholdMs = thresholdDays * DAY_MS;
  const resolvedSoonHours = normalizeSoonWindowHours(soonWindowHours, thresholdDays);
  const soonWindowMs = resolvedSoonHours * HOUR_MS;

  const itemId = Number(item?.itemId) || 0;
  const excluded = itemId > 0 && excludedSet.has(itemId);
  const sinceMs = item?.inBankSince ? Date.parse(item.inBankSince) : NaN;
  const hasValidSince = Number.isFinite(sinceMs) && sinceMs > 0;
  const ageMs = hasValidSince ? Math.max(0, nowMs - sinceMs) : null;
  const ageDays = ageMs !== null ? Math.floor(ageMs / DAY_MS) : null;
  const expiresAtMs = hasValidSince ? sinceMs + thresholdMs : null;
  const expiresAt = expiresAtMs !== null ? new Date(expiresAtMs).toISOString() : null;
  const remainingMs = expiresAtMs !== null ? expiresAtMs - nowMs : null;

  if (excluded) {
    return {
      status: 'excluded',
      excluded: true,
      ageMs,
      ageDays,
      remainingMs,
      overdueMs: 0,
      expiresAt,
      expiresAtMs,
      statusLabel: 'Excluded (keep)',
      shortBadge: 'Keep',
      urgencyRank: 4,
    };
  }

  if (!hasValidSince || remainingMs === null) {
    return {
      status: 'unknown',
      excluded: false,
      ageMs: null,
      ageDays: null,
      remainingMs: null,
      overdueMs: 0,
      expiresAt: null,
      expiresAtMs: null,
      statusLabel: 'Unknown age',
      shortBadge: null,
      urgencyRank: 3,
    };
  }

  if (remainingMs <= 0) {
    const overdueMs = Math.abs(remainingMs);
    const overdueText = overdueMs < HOUR_MS ? 'just expired' : `${formatLiquidationDelta(overdueMs)} overdue`;
    return {
      status: 'expired',
      excluded: false,
      ageMs,
      ageDays,
      remainingMs,
      overdueMs,
      expiresAt,
      expiresAtMs,
      statusLabel: `Expired · ${overdueText}`,
      shortBadge: 'Expired',
      urgencyRank: 0,
    };
  }

  if (remainingMs <= soonWindowMs) {
    return {
      status: 'expiring-soon',
      excluded: false,
      ageMs,
      ageDays,
      remainingMs,
      overdueMs: 0,
      expiresAt,
      expiresAtMs,
      statusLabel: `Expires in ${formatLiquidationDelta(remainingMs)}`,
      shortBadge: 'Expiring soon',
      urgencyRank: 1,
    };
  }

  return {
    status: 'active',
    excluded: false,
    ageMs,
    ageDays,
    remainingMs,
    overdueMs: 0,
    expiresAt,
    expiresAtMs,
    statusLabel: `Expires in ${formatLiquidationDelta(remainingMs)}`,
    shortBadge: null,
    urgencyRank: 2,
  };
}

export function compareLiquidationUrgency(a, b) {
  const la = a?.liquidation;
  const lb = b?.liquidation;
  const ra = la?.urgencyRank ?? 3;
  const rb = lb?.urgencyRank ?? 3;
  if (ra !== rb) return ra - rb;

  if (ra === 0 || ra === 1 || ra === 2) {
    const ta = la?.remainingMs ?? Number.MAX_SAFE_INTEGER;
    const tb = lb?.remainingMs ?? Number.MAX_SAFE_INTEGER;
    if (ta !== tb) return ta - tb;
  } else if (ra === 4) {
    const aa = la?.ageMs ?? -1;
    const ab = lb?.ageMs ?? -1;
    if (aa !== ab) return ab - aa;
  }

  return String(a?.name || '').localeCompare(String(b?.name || ''));
}

function itemStackCopper(item) {
  if (typeof item?.stackValueCopper === 'number' && Number.isFinite(item.stackValueCopper)) {
    return Math.max(0, item.stackValueCopper);
  }
  const qty = Math.max(0, Number(item?.count) || 0);
  const unit = Number(item?.ahPriceCopper ?? item?.vendorPriceCopper ?? 0) || 0;
  return Math.max(0, qty * unit);
}

export function annotateBankLiquidation(
  bank = [],
  {
    liquidationDays = 7,
    excludedItemIds = [],
    soonWindowHours = null,
    nowMs = Date.now(),
  } = {}
) {
  const thresholdDays = normalizeLiquidationDays(liquidationDays);
  const resolvedSoonHours = normalizeSoonWindowHours(soonWindowHours, thresholdDays);
  const excludedSet = new Set(
    (excludedItemIds || [])
      .map(id => Number(id))
      .filter(id => Number.isSafeInteger(id) && id > 0)
  );

  const counts = {
    expired: 0,
    expiringSoon: 0,
    actionable: 0,
    active: 0,
    excluded: 0,
    unknown: 0,
    total: 0,
  };
  const totals = {
    expiredUnits: 0,
    expiredCopper: 0,
    soonUnits: 0,
    soonCopper: 0,
    actionableUnits: 0,
    actionableCopper: 0,
  };

  const items = (bank || []).map(item => {
    const liquidation = classifyBankItemLiquidation(item, {
      liquidationDays: thresholdDays,
      excludedSet,
      soonWindowHours: resolvedSoonHours,
      nowMs,
    });
    const qty = Math.max(0, Number(item?.count) || 0);
    const val = itemStackCopper(item);
    counts.total += 1;
    if (liquidation.status === 'expired') {
      counts.expired += 1;
      counts.actionable += 1;
      totals.expiredUnits += qty;
      totals.expiredCopper += val;
      totals.actionableUnits += qty;
      totals.actionableCopper += val;
    } else if (liquidation.status === 'expiring-soon') {
      counts.expiringSoon += 1;
      counts.actionable += 1;
      totals.soonUnits += qty;
      totals.soonCopper += val;
      totals.actionableUnits += qty;
      totals.actionableCopper += val;
    } else if (liquidation.status === 'excluded') {
      counts.excluded += 1;
    } else if (liquidation.status === 'active') {
      counts.active += 1;
    } else {
      counts.unknown += 1;
    }
    return { ...item, liquidation };
  });

  return {
    items,
    counts,
    totals: {
      ...totals,
      expiredFormatted: formatCopper(totals.expiredCopper),
      soonFormatted: formatCopper(totals.soonCopper),
      actionableFormatted: formatCopper(totals.actionableCopper),
    },
    thresholdDays,
    soonWindowHours: resolvedSoonHours,
    soonWindowLabel: formatSoonWindowLabel(resolvedSoonHours),
    excludedCount: excludedSet.size,
  };
}

export function buildExpiredCopyText(items = [], thresholdDays = 7) {
  const expired = (items || [])
    .filter(item => item?.liquidation?.status === 'expired')
    .sort(compareLiquidationUrgency);
  if (!expired.length) return '';
  const lines = [`Expired guild bank items (${normalizeLiquidationDays(thresholdDays)}d+ threshold, ${expired.length}):`];
  for (const item of expired) {
    const qty = Number(item.count) || 1;
    const banks = Array.isArray(item.banks) && item.banks.length
      ? ` [${item.banks.map(b => `${b.sourceLabel || b.name} (${b.count})`).join(', ')}]`
      : '';
    const agePart = item.liquidation.ageDays !== null ? ` — ${item.liquidation.ageDays}d in bank` : '';
    lines.push(`- ${item.name}${qty > 1 ? ` ×${qty}` : ''}${banks}${agePart}`);
  }
  return lines.join('\n');
}
