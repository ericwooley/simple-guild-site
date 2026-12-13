import { reputationStanding } from './reputation.mjs';

const SYSTEM_MAILERS = new Set([
  'alliance auction house',
  'horde auction house',
  'blackwater auction house',
  'auction house',
  'the postmaster',
]);

const URL_RE = /(https?:\/\/[^\s<>"']+)/gi;

export function sanitizeProfilePlug(raw) {
  return String(raw || '')
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/\s{2,}/g, ' ')
    .trim()
    .slice(0, 160);
}

export function tokenizePlugText(text) {
  const value = String(text || '');
  if (!value) return [];
  const tokens = [];
  let lastIndex = 0;
  for (const match of value.matchAll(URL_RE)) {
    const idx = match.index ?? 0;
    if (idx > lastIndex) {
      tokens.push({ type: 'text', value: value.slice(lastIndex, idx) });
    }
    let rawUrl = match[0];
    let trailing = '';
    while (/[.,!?;:)\]]$/.test(rawUrl)) {
      trailing = rawUrl.slice(-1) + trailing;
      rawUrl = rawUrl.slice(0, -1);
    }
    let safeHref = '';
    try {
      const parsed = new URL(rawUrl);
      if (parsed.protocol === 'http:' || parsed.protocol === 'https:') {
        safeHref = parsed.href;
      }
    } catch {}
    if (safeHref) {
      tokens.push({ type: 'link', value: rawUrl, href: safeHref });
    } else {
      tokens.push({ type: 'text', value: rawUrl });
    }
    if (trailing) {
      tokens.push({ type: 'text', value: trailing });
    }
    lastIndex = idx + match[0].length;
  }
  if (lastIndex < value.length) {
    tokens.push({ type: 'text', value: value.slice(lastIndex) });
  }
  return tokens;
}

export function buildActivityHighlights(activityFeed, {
  guildName = 'Band of the Helping Hand',
  days = 7,
  label = null,
  nowMs = Date.now(),
  formatCopper = (v) => `${Number(v || 0)}c`,
} = {}) {
  const cutoffMs = days > 0 ? nowMs - days * 86400 * 1000 : 0;
  const periodLabel = label || (days === 1 ? 'Last 24 hours' : days > 0 ? `Last ${days} days` : 'All time');

  const filtered = (activityFeed || []).filter(entry => {
    if (!entry) return false;
    if (entry.kind !== 'commendation' && entry.kind !== 'donation') return false;
    if (entry.kind === 'donation') {
      const actor = String(entry.actorName || '').trim().toLowerCase();
      if (!actor || SYSTEM_MAILERS.has(actor)) return false;
    }
    if (cutoffMs > 0) {
      const ts = Date.parse(entry.createdAt || '');
      if (Number.isNaN(ts) || ts < cutoffMs) return false;
    }
    return true;
  });

  const commendations = filtered.filter(e => e.kind === 'commendation');
  const donations = filtered.filter(e => e.kind === 'donation');

  const helperCounts = new Map();
  for (const c of commendations) {
    const recipients = c.recipients?.length ? c.recipients : [{ characterName: c.characterName }];
    for (const r of recipients) {
      const name = String(r.characterName || '').trim();
      if (!name) continue;
      helperCounts.set(name, (helperCounts.get(name) ?? 0) + 1);
    }
  }
  const topHelpers = [...helperCounts.entries()]
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .slice(0, 5);

  const donorTotals = new Map();
  let totalDonatedCopper = 0;
  for (const d of donations) {
    const name = String(d.actorName || '').trim();
    const copper = Number(d.totalVendorCopper ?? d.moneyCopper ?? 0) || 0;
    totalDonatedCopper += copper;
    if (!name) continue;
    const prev = donorTotals.get(name) ?? { copper: 0, count: 0 };
    prev.copper += copper;
    prev.count += 1;
    donorTotals.set(name, prev);
  }
  const topDonors = [...donorTotals.entries()]
    .sort((a, b) => b[1].copper - a[1].copper || b[1].count - a[1].count || a[0].localeCompare(b[0]))
    .slice(0, 5);

  const lines = [`**${guildName} — Activity Highlights (${periodLabel})**`];
  if (!commendations.length && !donations.length) {
    lines.push('No thank-you notes or guild bank donations recorded in this period.');
    return lines.join('\n');
  }

  lines.push(`• Helping hands: ${commendations.length} ${commendations.length === 1 ? 'thank-you note' : 'thank-you notes'}`);
  if (donations.length) {
    const valPart = totalDonatedCopper > 0 ? ` (${formatCopper(totalDonatedCopper)})` : '';
    lines.push(`• Guild bank donations: ${donations.length} ${donations.length === 1 ? 'donation' : 'donations'}${valPart}`);
  }

  if (topHelpers.length) {
    lines.push('', '**Top Helpers**');
    for (const [name, count] of topHelpers) {
      lines.push(`• ${name} — ${count} ${count === 1 ? 'thank-you' : 'thank-yous'}`);
    }
  }

  if (topDonors.length) {
    lines.push('', '**Top Donors**');
    for (const [name, stats] of topDonors) {
      const valueText = stats.copper > 0 ? formatCopper(stats.copper) : `${stats.count} ${stats.count === 1 ? 'donation' : 'donations'}`;
      const suffix = stats.copper > 0 ? ` (${stats.count} ${stats.count === 1 ? 'donation' : 'donations'})` : '';
      lines.push(`• ${name} — ${valueText}${suffix}`);
    }
  }

  if (commendations.length) {
    lines.push('', '**Recent Thank-You Notes**');
    for (const c of commendations.slice(0, 8)) {
      const recipients = (c.recipients?.length ? c.recipients : [{ characterName: c.characterName }])
        .map(r => r.characterName)
        .filter(Boolean);
      const recStr = recipients.length > 1
        ? `${recipients.slice(0, -1).join(', ')} and ${recipients[recipients.length - 1]}`
        : (recipients[0] || 'a guildmate');
      const cleanMsg = String(c.message || '').replace(/\s+/g, ' ').trim();
      const snippet = cleanMsg.length > 140 ? `${cleanMsg.slice(0, 137)}…` : cleanMsg;
      lines.push(`• ${c.authorName} thanked ${recStr}: "${snippet}"`);
    }
  }

  return lines.join('\n');
}

function packGuildChatMessages(segments, { prefix = '/g ', maxLen = 250 } = {}) {
  const safeLimit = Math.min(255, Math.max(80, Number(maxLen) || 250));
  const cleanSegments = (segments || [])
    .map(s => String(s || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim())
    .filter(Boolean);
  if (!cleanSegments.length) return [];

  // Keep each logical section/entry on its own clean /g line so guild chat stays easy to scan.
  const bodyLimit = safeLimit - prefix.length;
  return cleanSegments.map((seg) => {
    const body = seg.length > bodyLimit
      ? `${seg.slice(0, Math.max(10, bodyLimit - 3)).trim()}...`
      : seg;
    const line = `${prefix}${body}`;
    return line.length <= 255 ? line : `${line.slice(0, 252)}...`;
  });
}

function compactChatCopper(copper) {
  const c = Math.max(0, Math.round(Number(copper) || 0));
  if (c >= 10000) return `${Math.round(c / 10000)}g`;
  if (c >= 100) return `${Math.round(c / 100)}s`;
  return `${c}c`;
}

function formatAhScanAge(isoOrMs, nowMs = Date.now()) {
  const ms = typeof isoOrMs === 'number' ? isoOrMs : Date.parse(isoOrMs || '');
  if (!Number.isFinite(ms) || ms <= 0) return null;
  const diffMs = Math.max(0, nowMs - ms);
  const mins = Math.floor(diffMs / 60000);
  if (mins < 2) return 'just now';
  if (mins < 60) return `${mins}m ago`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours}h ago`;
  const days = Math.floor(hours / 24);
  return `${days}d ago`;
}

function buildBankTreasurySegment({ bankAnalytics = null, nowMs = Date.now() } = {}) {
  const summary = bankAnalytics?.summary;
  const cashCopper = Math.max(0, Number(summary?.cashCopper) || 0);
  const itemValueCopper = Math.max(0, Number(summary?.itemValueCopper) || 0);
  const uniqueItems = Math.max(0, Number(summary?.uniqueItems) || 0);
  const hasCash = Boolean(summary && (summary.hasCashData || summary.cashEstimated === false || cashCopper > 0));

  if (!summary || (!hasCash && itemValueCopper <= 0 && uniqueItems <= 0)) {
    return [];
  }

  let cashText = '';
  if (hasCash) {
    const totalGold = `${compactChatCopper(cashCopper)} gold`;
    const sources = Array.isArray(summary.cashSources) ? summary.cashSources.filter(s => s && Number(s.copper) > 0) : [];
    if (sources.length > 1) {
      const breakdown = sources.map(s => `${compactChatCopper(s.copper)} ${s.label}`).join(', ');
      cashText = `${totalGold} [${breakdown}]`;
    } else {
      cashText = totalGold;
    }
  }

  let assetText = '';
  if (itemValueCopper > 0) {
    const isVendorOnly = summary.ahPricedUnique === 0 && !summary.ahObservedAt;
    if (isVendorOnly) {
      assetText = `~${compactChatCopper(itemValueCopper)} est. assets at vendor value`;
    } else {
      const scanAge = formatAhScanAge(summary.ahObservedAt, nowMs);
      assetText = scanAge
        ? `~${compactChatCopper(itemValueCopper)} est. assets at AH prices, scanned ${scanAge}`
        : `~${compactChatCopper(itemValueCopper)} est. assets at last AH scan`;
    }
  }

  if (hasCash && itemValueCopper > 0) {
    const totalCopper = cashCopper + itemValueCopper;
    const uniquePart = uniqueItems > 0 ? `; ${uniqueItems} unique` : '';
    return [`Guild bank: ~${compactChatCopper(totalCopper)} est. total (${cashText} + ${assetText}${uniquePart})`];
  }
  if (itemValueCopper > 0) {
    const uniquePart = uniqueItems > 0 ? ` (${uniqueItems} unique)` : '';
    return [`Guild bank: ${assetText}${uniquePart}`];
  }
  const parts = [];
  if (hasCash) parts.push(cashText);
  if (uniqueItems > 0) parts.push(`${uniqueItems} unique`);
  return parts.length ? [`Guild bank: ${parts.join(', ')}`] : [];
}

function isGearItemClass(itemClass) {
  const cls = String(itemClass || '').trim().toLowerCase();
  return cls === 'armor' || cls === 'weapon';
}

function buildLiquidationSegment({ bank = [], nowMs = Date.now(), liquidationDays = 7, excludedItemIds = [] } = {}) {
  const thresholdDays = Math.max(1, Math.min(365, Math.floor(Number(liquidationDays) || 7)));
  const thresholdMs = thresholdDays * 86400 * 1000;
  const excludedSet = new Set((excludedItemIds || []).map(id => Number(id)).filter(id => Number.isSafeInteger(id) && id > 0));
  const aging = (bank || [])
    .filter(item => {
      if (!item || !item.name) return false;
      const itemId = Number(item.itemId) || 0;
      if (itemId > 0 && excludedSet.has(itemId)) return false;
      const sinceMs = Date.parse(item.inBankSince || '');
      return !Number.isNaN(sinceMs) && (nowMs - sinceMs) >= thresholdMs;
    })
    .map(item => {
      const sinceMs = Date.parse(item.inBankSince);
      const ageDays = Math.floor((nowMs - sinceMs) / (86400 * 1000));
      const reqLvl = Number(item.requiredLevel) || 0;
      return {
        name: String(item.name).trim(),
        requiredLevel: reqLvl > 1 && isGearItemClass(item.itemClass) ? reqLvl : null,
        ageDays,
      };
    })
    .sort((a, b) => b.ageDays - a.ageDays || a.name.localeCompare(b.name));

  if (!aging.length) return [];
  const entries = aging.map(g => (g.requiredLevel ? `${g.name} (Lv${g.requiredLevel})` : g.name));
  const firstHead = `Claim before liquidation (${thresholdDays}d+ in bank, ${aging.length}): `;
  const contHead = 'Liquidation (cont): ';
  const maxBody = 240;
  const lines = [];
  let current = firstHead;
  let itemCount = 0;
  for (const entry of entries) {
    const candidate = itemCount === 0 ? `${current}${entry}` : `${current}, ${entry}`;
    if (candidate.length <= maxBody || itemCount === 0) {
      current = candidate;
      itemCount += 1;
    } else {
      lines.push(current);
      current = `${contHead}${entry}`;
      itemCount = 1;
    }
  }
  if (itemCount > 0) lines.push(current);
  return lines;
}

function buildBankHighlightSegments({ bank = [], bankAnalytics = null, nowMs = Date.now(), formatCopper = (v) => `${Number(v || 0)}c`, includeLiquidation = true, liquidationDays = 7, excludedItemIds = [] } = {}) {
  return [
    ...buildBankTreasurySegment({ bankAnalytics, nowMs }),
    ...(includeLiquidation ? buildLiquidationSegment({ bank, nowMs, liquidationDays, excludedItemIds }) : []),
  ];
}

function buildThankYouQuoteSegments(activityFeed, { days = 7, nowMs = Date.now(), maxQuotes = 2 } = {}) {
  const cutoffMs = days > 0 ? nowMs - days * 86400 * 1000 : 0;
  const commendations = (activityFeed || []).filter(entry => {
    if (!entry || entry.kind !== 'commendation') return false;
    if (cutoffMs > 0) {
      const ts = Date.parse(entry.createdAt || '');
      if (Number.isNaN(ts) || ts < cutoffMs) return false;
    }
    return true;
  });
  return commendations.slice(0, Math.max(0, maxQuotes)).map(c => {
    const recipients = (c.recipients?.length ? c.recipients : [{ characterName: c.characterName }])
      .map(r => r.characterName)
      .filter(Boolean);
    const recStr = recipients.length > 1
      ? `${recipients.slice(0, -1).join(', ')} & ${recipients[recipients.length - 1]}`
      : (recipients[0] || 'a guildmate');
    const cleanMsg = String(c.message || '').replace(/\s+/g, ' ').trim();
    const snippet = cleanMsg.length > 90 ? `${cleanMsg.slice(0, 87)}...` : cleanMsg;
    return `${c.authorName} -> ${recStr}: "${snippet}"`;
  });
}

export function buildGuildChatHighlights(activityFeed, {
  guildName = 'Band of the Helping Hand',
  days = 7,
  label = null,
  nowMs = Date.now(),
  formatCopper = compactChatCopper,
  maxLen = 250,
  prefixMessage = '',
  postfixMessage = '',
  bank = [],
  bankAnalytics = null,
  includeQuotes = true,
  maxQuotes = 2,
} = {}) {
  const cutoffMs = days > 0 ? nowMs - days * 86400 * 1000 : 0;
  const shortPeriod = label || (days === 1 ? '24h' : days > 0 ? `${days}d` : 'All-time');
  const cleanPrefix = String(prefixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim();
  const cleanPostfix = String(postfixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim();
  const bankSegments = buildBankHighlightSegments({ bank, bankAnalytics, nowMs, formatCopper: compactChatCopper });

  const filtered = (activityFeed || []).filter(entry => {
    if (!entry) return false;
    if (entry.kind !== 'commendation' && entry.kind !== 'donation') return false;
    if (entry.kind === 'donation') {
      const actor = String(entry.actorName || '').trim().toLowerCase();
      if (!actor || SYSTEM_MAILERS.has(actor)) return false;
    }
    if (cutoffMs > 0) {
      const ts = Date.parse(entry.createdAt || '');
      if (Number.isNaN(ts) || ts < cutoffMs) return false;
    }
    return true;
  });

  const commendations = filtered.filter(e => e.kind === 'commendation');
  const donations = filtered.filter(e => e.kind === 'donation');

  if (!commendations.length && !donations.length) {
    const emptySegments = [];
    if (cleanPrefix) emptySegments.push(cleanPrefix);
    emptySegments.push(`[${shortPeriod} Recap] No thank-you notes or bank donations recorded yet.`);
    emptySegments.push(...bankSegments);
    if (cleanPostfix) emptySegments.push(cleanPostfix);
    return packGuildChatMessages(emptySegments, { maxLen });
  }

  const helperCounts = new Map();
  for (const c of commendations) {
    const recipients = c.recipients?.length ? c.recipients : [{ characterName: c.characterName }];
    for (const r of recipients) {
      const name = String(r.characterName || '').trim();
      if (!name) continue;
      helperCounts.set(name, (helperCounts.get(name) ?? 0) + 1);
    }
  }
  const topHelpers = [...helperCounts.entries()]
    .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
    .slice(0, 5);

  const donorTotals = new Map();
  let totalDonatedCopper = 0;
  for (const d of donations) {
    const name = String(d.actorName || '').trim();
    const copper = Number(d.totalVendorCopper ?? d.moneyCopper ?? 0) || 0;
    totalDonatedCopper += copper;
    if (!name) continue;
    const prev = donorTotals.get(name) ?? { copper: 0, count: 0 };
    prev.copper += copper;
    prev.count += 1;
    donorTotals.set(name, prev);
  }
  const topDonors = [...donorTotals.entries()]
    .sort((a, b) => b[1].copper - a[1].copper || b[1].count - a[1].count || a[0].localeCompare(b[0]))
    .slice(0, 5);

  const segments = [];
  if (cleanPrefix) segments.push(cleanPrefix);
  const summaryParts = [];
  if (commendations.length) summaryParts.push(`${commendations.length} ${commendations.length === 1 ? 'thank-you' : 'thank-yous'}`);
  if (donations.length) {
    const val = totalDonatedCopper > 0 ? ` (${compactChatCopper(totalDonatedCopper)})` : '';
    summaryParts.push(`${donations.length} ${donations.length === 1 ? 'donation' : 'donations'}${val}`);
  }
  segments.push(`[${shortPeriod} Recap] ${summaryParts.join(' & ')}!`);

  if (topHelpers.length) {
    segments.push(`Top helpers: ${topHelpers.map(([n, cnt]) => `${n} (${cnt})`).join(', ')}`);
  }
  if (topDonors.length) {
    segments.push(`Top donors: ${topDonors.map(([n, st]) => `${n} (${st.copper > 0 ? compactChatCopper(st.copper) : `${st.count}x`})`).join(', ')}`);
  }
  if (includeQuotes) {
    segments.push(...buildThankYouQuoteSegments(activityFeed, { days, nowMs, maxQuotes }));
  }
  segments.push(...bankSegments);
  if (cleanPostfix) segments.push(cleanPostfix);

  return packGuildChatMessages(segments, { maxLen });
}

export function buildGuildLeaderboardMessages(roster, {
  guildName = 'Band of the Helping Hand',
  formatCopper = compactChatCopper,
  maxLen = 250,
  reputationOnly = false,
} = {}) {
  // Roll up alt scores into their primary character so no alt activity is lost and no player appears twice.
  const byPrimary = new Map();
  for (const m of roster || []) {
    if (!m || !m.name || m.isBankAlt) continue;
    const key = m.primaryCharacter?.id || m.id || m.name.toLowerCase();
    const displayName = m.primaryCharacter?.name || m.name;
    let agg = byPrimary.get(key);
    if (!agg) {
      agg = {
        name: displayName,
        helpingPoints: 0,
        donationPoints: 0,
        reputationCount: 0,
        commendationCount: 0,
        donatedCopper: 0,
        standingLabel: null,
        seenPrimary: false,
      };
      byPrimary.set(key, agg);
    }
    if (!m.primaryCharacter) {
      agg.name = m.name;
      agg.seenPrimary = true;
      if (m.reputation?.label) agg.standingLabel = m.reputation.label;
    }
    const helpPts = Number(m.helpingPoints) || 0;
    const donPts = Number(m.donationPoints) || 0;
    const repCnt = Number(m.reputationCount) || 0;
    agg.helpingPoints += helpPts;
    agg.donationPoints += donPts;
    agg.reputationCount += repCnt > 0 ? repCnt : (helpPts + donPts);
    agg.commendationCount += Number(m.commendationCount) || 0;
    agg.donatedCopper += Number(m.donatedCopper) || 0;
  }

  const rolled = [...byPrimary.values()].map(a => {
    const standing = reputationStanding(a.reputationCount);
    const rawLabel = standing?.label || a.standingLabel || 'Neutral';
    const cleanLabel = String(rawLabel).replace(/\s*\(\d+\)\s*$/, '').trim() || 'Neutral';
    return { ...a, standingLabel: cleanLabel };
  });

  const topRep = rolled
    .filter(m => m.reputationCount > 0)
    .sort((a, b) => (b.reputationCount - a.reputationCount) || a.name.localeCompare(b.name))
    .slice(0, 5);

  const topHelpers = rolled
    .filter(m => m.commendationCount > 0 || m.helpingPoints > 0)
    .sort((a, b) => (b.helpingPoints - a.helpingPoints) || (b.commendationCount - a.commendationCount) || a.name.localeCompare(b.name))
    .slice(0, 5);

  const topDonors = rolled
    .filter(m => m.donatedCopper > 0)
    .sort((a, b) => (b.donatedCopper - a.donatedCopper) || a.name.localeCompare(b.name))
    .slice(0, 5);

  if (!topRep.length && !topHelpers.length && !topDonors.length) {
    return packGuildChatMessages([`[Guild Leaderboard] No reputation, thank-yous, or bank donations recorded yet.`], { maxLen });
  }

  const safeLimit = Math.min(255, Math.max(80, Number(maxLen) || 250)) - 11;
  const segments = [];
  const pushCategory = (heading, items) => {
    if (!items.length) return;
    let cur = `${heading}: ${items[0]}`;
    for (let i = 1; i < items.length; i += 1) {
      const next = `${cur}, ${items[i]}`;
      if (next.length <= safeLimit) {
        cur = next;
      } else {
        segments.push(cur);
        cur = `${heading} (cont): ${items[i]}`;
      }
    }
    segments.push(cur);
  };

  if (topRep.length) {
    pushCategory('[Guild Leaderboard] Top Reputation', topRep.map((m, i) => `#${i + 1} ${m.name} (${m.standingLabel}, ${m.reputationCount})`));
  }
  if (!reputationOnly && topHelpers.length) {
    const hPrefix = segments.length ? 'Top Helpers' : '[Guild Leaderboard] Top Helpers';
    pushCategory(hPrefix, topHelpers.map((m, i) => `#${i + 1} ${m.name} (${m.commendationCount} ${m.commendationCount === 1 ? 'thank' : 'thanks'})`));
  }
  if (!reputationOnly && topDonors.length) {
    const dPrefix = segments.length ? 'Top Donors' : '[Guild Leaderboard] Top Donors';
    pushCategory(dPrefix, topDonors.map((m, i) => `#${i + 1} ${m.name} (${compactChatCopper(m.donatedCopper)})`));
  }

  return packGuildChatMessages(segments, { maxLen });
}

export function buildCombinedGuildUpdateMessages({
  activityFeed = [],
  roster = [],
  guildName = 'Band of the Helping Hand',
  days = 7,
  label = null,
  nowMs = Date.now(),
  formatCopper = (v) => `${Number(v || 0)}c`,
  maxLen = 250,
  prefixMessage = '',
  postfixMessage = '',
  bank = [],
  bankAnalytics = null,
  separator = '--- === ---',
  includePrefix = true,
  includeRecap = true,
  includeQuotes = true,
  includeBank = true,
  includeLiquidation = true,
  liquidationDays = 7,
  liquidationExcludedItemIds = [],
  includeLeaderboard = true,
  includePostfix = true,
} = {}) {
  const cleanPrefix = includePrefix ? String(prefixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim() : '';
  const cleanPostfix = includePostfix ? String(postfixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim() : '';
  const cleanSep = String(separator || '--- === ---').replace(/\|/g, '/').replace(/\s+/g, ' ').trim();

  const stripPrefixAndPart = (lines) =>
    (lines || [])
      .map(l => String(l || '').replace(/^\/g\s+/i, '').replace(/^\(\d+\/\d+\)\s*/, '').trim())
      .filter(Boolean);

  const recapBody = includeRecap
    ? stripPrefixAndPart(
        buildGuildChatHighlights(activityFeed, {
          guildName,
          days,
          label,
          nowMs,
          formatCopper,
          maxLen,
          includeQuotes: false,
        })
      )
    : [];
  const quoteBody = includeQuotes
    ? stripPrefixAndPart(packGuildChatMessages(buildThankYouQuoteSegments(activityFeed, { days, nowMs, maxQuotes: 2 }), { maxLen }))
    : [];

  const bankSegments = [
    ...(includeBank ? buildBankTreasurySegment({ bankAnalytics, nowMs }) : []),
    ...(includeLiquidation ? buildLiquidationSegment({ bank, nowMs, liquidationDays, excludedItemIds: liquidationExcludedItemIds }) : []),
  ];
  const bankBody = bankSegments.length ? stripPrefixAndPart(packGuildChatMessages(bankSegments, { maxLen })) : [];
  const mainBody = [...recapBody, ...quoteBody, ...bankBody];

  const leaderboardBody = includeLeaderboard
    ? stripPrefixAndPart(
        buildGuildLeaderboardMessages(roster, {
          guildName,
          formatCopper,
          maxLen,
          reputationOnly: includeRecap,
        })
      )
    : [];

  const rawLines = [];
  if (cleanPrefix) rawLines.push(cleanPrefix.slice(0, 240));
  rawLines.push(...mainBody);
  if (mainBody.length && leaderboardBody.length && cleanSep) {
    rawLines.push(cleanSep.slice(0, 240));
  }
  rawLines.push(...leaderboardBody);
  if (cleanPostfix) rawLines.push(cleanPostfix.slice(0, 240));

  return rawLines.map(line => {
    const full = `/g ${line}`;
    return full.length <= 255 ? full : `${full.slice(0, 252)}...`;
  });
}

export function buildStatusUpdateParts({
  activityFeed = [],
  roster = [],
  guildName = 'Band of the Helping Hand',
  nowMs = Date.now(),
  formatCopper = (v) => `${Number(v || 0)}c`,
  maxLen = 250,
  bank = [],
  bankAnalytics = null,
  liquidationDays = 7,
  liquidationExcludedItemIds = [],
} = {}) {
  const strip = (lines) =>
    (lines || [])
      .map(l => String(l || '').replace(/^\/g\s+/i, '').replace(/^\(\d+\/\d+\)\s*/, '').trim())
      .filter(Boolean);
  const byDays = {};
  const quotesByDays = {};
  for (const d of [1, 7, 30, 0]) {
    byDays[String(d)] = strip(buildGuildChatHighlights(activityFeed, { guildName, days: d, nowMs, formatCopper, maxLen, includeQuotes: false }));
    quotesByDays[String(d)] = strip(packGuildChatMessages(buildThankYouQuoteSegments(activityFeed, { days: d, nowMs, maxQuotes: 2 }), { maxLen }));
  }
  const bankTreasury = strip(packGuildChatMessages(buildBankTreasurySegment({ bankAnalytics, nowMs }), { maxLen }));
  const liquidation = strip(packGuildChatMessages(buildLiquidationSegment({ bank, nowMs, liquidationDays, excludedItemIds: liquidationExcludedItemIds }), { maxLen }));
  const leaderboard = strip(buildGuildLeaderboardMessages(roster, { guildName, formatCopper, maxLen, reputationOnly: false }));
  const leaderboardRepOnly = strip(buildGuildLeaderboardMessages(roster, { guildName, formatCopper, maxLen, reputationOnly: true }));
  const bankItems = [];
  const seenItemIds = new Set();
  for (const item of bank || []) {
    if (!item || !item.name) continue;
    const itemId = Number(item.itemId) || 0;
    if (itemId <= 0 || seenItemIds.has(itemId)) continue;
    seenItemIds.add(itemId);
    const sinceMs = Date.parse(item.inBankSince || '');
    const ageDays = Number.isNaN(sinceMs) ? 0 : Math.max(0, Math.floor((nowMs - sinceMs) / 86400000));
    const reqLvl = Number(item.requiredLevel) || 0;
    bankItems.push({
      itemId,
      name: String(item.name).trim(),
      itemClass: item.itemClass || '',
      requiredLevel: reqLvl > 1 && isGearItemClass(item.itemClass) ? reqLvl : null,
      ageDays,
    });
  }
  bankItems.sort((a, b) => b.ageDays - a.ageDays || a.name.localeCompare(b.name));
  return { byDays, quotesByDays, bankTreasury, liquidation, leaderboard, leaderboardRepOnly, bankItems };
}
