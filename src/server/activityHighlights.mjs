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

  // Reserve room for optional "(N/M) " part marker when split into multiple messages.
  const reservePartTag = 8;
  const bodyLimit = safeLimit - prefix.length - reservePartTag;
  const rawChunks = [];
  let current = '';

  const pushSegment = (seg) => {
    let text = seg;
    if (text.length > bodyLimit) {
      text = `${text.slice(0, Math.max(10, bodyLimit - 3)).trim()}...`;
    }
    if (!current) {
      current = text;
      return;
    }
    const sep = ' - ';
    if (current.length + sep.length + text.length <= bodyLimit) {
      current = `${current}${sep}${text}`;
    } else {
      rawChunks.push(current);
      current = text;
    }
  };

  for (const seg of cleanSegments) pushSegment(seg);
  if (current) rawChunks.push(current);

  if (rawChunks.length === 1) {
    const single = `${prefix}${rawChunks[0]}`;
    return [single.length <= 255 ? single : `${single.slice(0, 252)}...`];
  }
  return rawChunks.map((chunk, idx) => {
    const line = `${prefix}(${idx + 1}/${rawChunks.length}) ${chunk}`;
    return line.length <= 255 ? line : `${line.slice(0, 252)}...`;
  });
}

const EQUIPMENT_CLASSES = new Set(['armor', 'weapon']);

function buildBankHighlightSegments({ bank = [], bankAnalytics = null, nowMs = Date.now(), formatCopper = (v) => `${Number(v || 0)}c` } = {}) {
  const out = [];
  const summary = bankAnalytics?.summary;
  if (summary && (summary.hasCashData || summary.itemValueCopper > 0 || summary.uniqueItems > 0)) {
    const parts = [];
    if (summary.hasCashData) parts.push(`${formatCopper(summary.cashCopper)} gold`);
    if (summary.itemValueCopper > 0) parts.push(`${formatCopper(summary.itemValueCopper)} in items`);
    if (summary.uniqueItems > 0) parts.push(`${summary.uniqueItems} unique`);
    if (parts.length) {
      out.push(`Guild bank: ${parts.join(', ')}`);
    }
  }

  const weekMs = 7 * 86400 * 1000;
  const agingGear = (bank || [])
    .filter(item => {
      if (!item || !item.name) return false;
      const cls = String(item.itemClass || '').trim().toLowerCase();
      if (!EQUIPMENT_CLASSES.has(cls)) return false;
      const sinceMs = Date.parse(item.inBankSince || '');
      return !Number.isNaN(sinceMs) && (nowMs - sinceMs) >= weekMs;
    })
    .map(item => {
      const sinceMs = Date.parse(item.inBankSince);
      const ageDays = Math.floor((nowMs - sinceMs) / (86400 * 1000));
      return {
        name: String(item.name).trim(),
        requiredLevel: Number(item.requiredLevel) > 0 ? Number(item.requiredLevel) : null,
        ageDays,
      };
    })
    .sort((a, b) => b.ageDays - a.ageDays || a.name.localeCompare(b.name));

  if (agingGear.length > 0) {
    const shown = agingGear.slice(0, 6).map(g => {
      const meta = [g.requiredLevel ? `Lv${g.requiredLevel}` : null, `${g.ageDays}d`].filter(Boolean).join(', ');
      return `${g.name} (${meta})`;
    });
    const extra = agingGear.length > shown.length ? ` (+${agingGear.length - shown.length} more)` : '';
    out.push(`Gear 7d+ in bank (${agingGear.length}): ${shown.join(', ')}${extra}`);
  }
  return out;
}

export function buildGuildChatHighlights(activityFeed, {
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
} = {}) {
  const cutoffMs = days > 0 ? nowMs - days * 86400 * 1000 : 0;
  const shortPeriod = label || (days === 1 ? '24h' : days > 0 ? `${days}d` : 'All-time');
  const cleanPrefix = String(prefixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim();
  const cleanPostfix = String(postfixMessage || '').replace(/\|/g, '/').replace(/\s+/g, ' ').trim();
  const bankSegments = buildBankHighlightSegments({ bank, bankAnalytics, nowMs, formatCopper });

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
    const val = totalDonatedCopper > 0 ? ` (${formatCopper(totalDonatedCopper)})` : '';
    summaryParts.push(`${donations.length} ${donations.length === 1 ? 'donation' : 'donations'}${val}`);
  }
  segments.push(`[${shortPeriod} Recap] ${summaryParts.join(' & ')}!`);

  if (topHelpers.length) {
    segments.push(`Top helpers: ${topHelpers.map(([n, cnt]) => `${n} (${cnt})`).join(', ')}`);
  }
  if (topDonors.length) {
    segments.push(`Top donors: ${topDonors.map(([n, st]) => `${n} (${st.copper > 0 ? formatCopper(st.copper) : `${st.count}x`})`).join(', ')}`);
  }
  for (const c of commendations.slice(0, 6)) {
    const recipients = (c.recipients?.length ? c.recipients : [{ characterName: c.characterName }])
      .map(r => r.characterName)
      .filter(Boolean);
    const recStr = recipients.length > 1
      ? `${recipients.slice(0, -1).join(', ')} & ${recipients[recipients.length - 1]}`
      : (recipients[0] || 'a guildmate');
    const cleanMsg = String(c.message || '').replace(/\s+/g, ' ').trim();
    const snippet = cleanMsg.length > 90 ? `${cleanMsg.slice(0, 87)}...` : cleanMsg;
    segments.push(`${c.authorName} -> ${recStr}: "${snippet}"`);
  }
  segments.push(...bankSegments);
  if (cleanPostfix) segments.push(cleanPostfix);

  return packGuildChatMessages(segments, { maxLen });
}

export function buildGuildLeaderboardMessages(roster, {
  guildName = 'Band of the Helping Hand',
  formatCopper = (v) => `${Number(v || 0)}c`,
  maxLen = 250,
} = {}) {
  const primaries = (roster || []).filter(m => m && m.name && !m.primaryCharacter);

  const topRep = primaries
    .filter(m => (Number(m.reputationCount) || 0) > 0)
    .sort((a, b) => (b.reputationCount - a.reputationCount) || a.name.localeCompare(b.name))
    .slice(0, 5);

  const topHelpers = primaries
    .filter(m => (Number(m.commendationCount) || 0) > 0 || (Number(m.helpingPoints) || 0) > 0)
    .sort((a, b) => (b.helpingPoints - a.helpingPoints) || (b.commendationCount - a.commendationCount) || a.name.localeCompare(b.name))
    .slice(0, 5);

  const topDonors = primaries
    .filter(m => (Number(m.donatedCopper) || 0) > 0)
    .sort((a, b) => (b.donatedCopper - a.donatedCopper) || a.name.localeCompare(b.name))
    .slice(0, 5);

  if (!topRep.length && !topHelpers.length && !topDonors.length) {
    return packGuildChatMessages([`[Guild Leaderboard] No reputation, thank-yous, or bank donations recorded yet.`], { maxLen });
  }

  const segments = [];
  if (topRep.length) {
    const items = topRep.map((m, i) => {
      const standing = m.reputation?.label ? `${m.reputation.label}, ` : '';
      return `#${i + 1} ${m.name} (${standing}${m.reputationCount} pts)`;
    });
    segments.push(`[Guild Leaderboard] Top Reputation: ${items.join(', ')}`);
  }
  if (topHelpers.length) {
    const items = topHelpers.map((m, i) => {
      const cnt = Number(m.commendationCount) || 0;
      return `#${i + 1} ${m.name} (${cnt} ${cnt === 1 ? 'thank' : 'thanks'})`;
    });
    segments.push(`${segments.length ? '' : '[Guild Leaderboard] '}Top Helpers: ${items.join(', ')}`);
  }
  if (topDonors.length) {
    const items = topDonors.map((m, i) => `#${i + 1} ${m.name} (${formatCopper(m.donatedCopper)})`);
    segments.push(`${segments.length ? '' : '[Guild Leaderboard] '}Top Donors: ${items.join(', ')}`);
  }

  return packGuildChatMessages(segments, { maxLen });
}
