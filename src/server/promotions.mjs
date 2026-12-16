import { normalize } from './domain.mjs';

export const DEFAULT_PROMOTION_MIN_MAIN_LEVEL = 30;

function rankEntries(ranks = [], roster = []) {
  const byIndex = new Map();
  for (const r of ranks || []) {
    if (!Number.isSafeInteger(r?.rankIndex) || r.rankIndex < 0) continue;
    const name = typeof r.name === 'string' && r.name.trim() ? r.name.trim() : `Rank ${r.rankIndex}`;
    byIndex.set(r.rankIndex, name);
  }
  for (const m of roster || []) {
    if (!Number.isSafeInteger(m?.guildRankIndex) || m.guildRankIndex < 0) continue;
    if (!byIndex.has(m.guildRankIndex) || /^Rank \d+$/i.test(byIndex.get(m.guildRankIndex))) {
      const name = typeof m.guildRank === 'string' && m.guildRank.trim() ? m.guildRank.trim() : `Rank ${m.guildRankIndex}`;
      byIndex.set(m.guildRankIndex, name);
    }
  }
  return [...byIndex.entries()]
    .sort((a, b) => a[0] - b[0])
    .map(([rankIndex, name]) => ({ rankIndex, name }));
}

export function resolveMemberPromotionRanks(ranks = [], roster = []) {
  const entries = rankEntries(ranks, roster);
  if (!entries.length) return null;

  const memberRank = entries.find(e => e.rankIndex >= 1 && /\bmember\b/i.test(e.name)) ?? null;
  const initiateRank = entries.find(e => e.rankIndex >= 1 && /\binitiate\b/i.test(e.name)) ?? null;

  if (memberRank) {
    const hasLowerRank = entries.some(e => e.rankIndex > memberRank.rankIndex);
    if (!hasLowerRank && !initiateRank) return null;
    return {
      targetRankIndex: memberRank.rankIndex,
      targetRankName: memberRank.name,
      initiateRankIndex: initiateRank?.rankIndex ?? null,
    };
  }

  if (initiateRank && initiateRank.rankIndex >= 2) {
    const targetIdx = initiateRank.rankIndex - 1;
    const targetEntry = entries.find(e => e.rankIndex === targetIdx);
    return {
      targetRankIndex: targetIdx,
      targetRankName: targetEntry?.name || 'Member',
      initiateRankIndex: initiateRank.rankIndex,
    };
  }

  const maxIndex = entries[entries.length - 1].rankIndex;
  if (maxIndex >= 2) {
    const targetIdx = maxIndex - 1;
    const targetEntry = entries.find(e => e.rankIndex === targetIdx);
    return {
      targetRankIndex: targetIdx,
      targetRankName: targetEntry?.name || 'Member',
      initiateRankIndex: maxIndex,
    };
  }

  return null;
}

export function computePendingMemberPromotions({
  ranks = [],
  roster = [],
  accounts = [],
  minMainLevel = DEFAULT_PROMOTION_MIN_MAIN_LEVEL,
} = {}) {
  const rankRule = resolveMemberPromotionRanks(ranks, roster);
  if (!rankRule || rankRule.targetRankIndex < 1) return [];

  const threshold = Number.isSafeInteger(minMainLevel) && minMainLevel >= 1 ? minMainLevel : DEFAULT_PROMOTION_MIN_MAIN_LEVEL;

  const rosterById = new Map();
  const rosterByNorm = new Map();
  for (const m of roster || []) {
    if (!m?.name) continue;
    if (m.id) rosterById.set(m.id, m);
    const n = normalize(m.name);
    if (n && !rosterByNorm.has(n)) rosterByNorm.set(n, m);
  }

  const results = [];
  const seenCharNorms = new Set();

  for (const acct of accounts || []) {
    if (!acct?.hasSignedIn) continue;
    const acctChars = Array.isArray(acct.characters) ? acct.characters : [];
    if (!acctChars.length) continue;

    // Resolve each account character's best known level (comparing account sync vs live guild roster)
    const enriched = acctChars
      .filter(c => c && c.name && c.verified !== false)
      .map(c => {
        const rosterMatch = (c.id ? rosterById.get(c.id) : null)
          ?? (c.name ? rosterByNorm.get(normalize(c.name)) : null)
          ?? null;
        const acctLevel = Number.isSafeInteger(c.level) ? c.level : 0;
        const rosterLevel = Number.isSafeInteger(rosterMatch?.level) ? rosterMatch.level : 0;
        return {
          id: c.id || rosterMatch?.id || '',
          name: rosterMatch?.name || c.name,
          level: Math.max(acctLevel, rosterLevel),
          isPrimary: Boolean(acct.primaryCharacterId && (c.id === acct.primaryCharacterId || rosterMatch?.id === acct.primaryCharacterId)),
          rosterMatch,
        };
      });

    if (!enriched.length) continue;

    // Prefer the designated primary character if it meets the threshold, otherwise the highest-level verified character >= threshold
    const primaryQualifying = enriched.find(c => c.isPrimary && c.level >= threshold) ?? null;
    const highestQualifying = [...enriched]
      .filter(c => c.level >= threshold)
      .sort((a, b) => b.level - a.level || Number(Boolean(b.rosterMatch)) - Number(Boolean(a.rosterMatch)) || a.name.localeCompare(b.name))[0]
      ?? null;
    const qualifyingMain = primaryQualifying ?? highestQualifying;
    if (!qualifyingMain) continue;

    // Collect every in-guild character on this account currently ranked below Member
    const mainNorm = normalize(qualifyingMain.name);
    for (const entry of enriched) {
      const rm = entry.rosterMatch;
      if (!rm || !Number.isSafeInteger(rm.guildRankIndex)) continue;
      if (rm.guildRankIndex <= rankRule.targetRankIndex) continue;
      const charNorm = normalize(rm.name);
      if (!charNorm || seenCharNorms.has(charNorm)) continue;
      seenCharNorms.add(charNorm);
      results.push({
        characterId: rm.id || entry.id,
        name: rm.name,
        level: entry.level,
        className: rm.className || null,
        currentRank: rm.guildRank || `Rank ${rm.guildRankIndex}`,
        currentRankIndex: rm.guildRankIndex,
        targetRank: rankRule.targetRankName,
        targetRankIndex: rankRule.targetRankIndex,
        mainName: qualifyingMain.name,
        mainLevel: qualifyingMain.level,
        isAlt: charNorm !== mainNorm,
      });
    }
  }

  return results.sort((a, b) =>
    a.mainName.localeCompare(b.mainName)
    || Number(a.isAlt) - Number(b.isAlt)
    || b.level - a.level
    || a.name.localeCompare(b.name)
  );
}
