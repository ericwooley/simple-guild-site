import { normalize } from './domain.mjs';
import { reputationStanding } from './reputation.mjs';
import { percentileQualityClass } from './rarity.mjs';

/**
 * Pure account-wide honor rollup and Graduate (alumni) roster builder.
 *
 * Keeps graduated mains linked to their account so:
 * - Alts remaining in the guild still point to their graduated primary character and inherit
 *   account-wide honor standing.
 * - Graduates who left the guild remain visible in the community directory with their
 *   retained honor standing, profile plug, and alt relationships.
 * - Member-facing profileBadges expose only positive honor standing (no gold/debt balances).
 */
export function buildCommunityRosterAndBadges({
  baseRoster = [],
  memberships = [],
  accountCharacters = [],
  accountIdByCharId = new Map(),
  accountIdByCharNorm = new Map(),
  plugByAccountId = new Map(),
  commendationStats = () => ({ count: 0, points: 0 }),
  donationStats = () => ({ count: 0, copperBig: 0n }),
  manualContribStats = () => ({ count: 0, copperBig: 0n }),
  withdrawStats = null,
  donationHonorPoints = () => 0,
  formatCopper = () => '0c',
  formatSignedCopper = null,
  clampSafeInt = (v) => Number(v || 0),
  guildRealm = '',
} = {}) {
  const signedFormatter = typeof formatSignedCopper === 'function' ? formatSignedCopper : formatCopper;
  const membershipByAccountId = new Map();
  const primaryByAccountId = new Map();
  for (const m of memberships || []) {
    if (!m?.accountId) continue;
    membershipByAccountId.set(m.accountId, {
      accountId: m.accountId,
      role: m.role || 'member',
      membershipStatus: m.membershipStatus === 'alumni' ? 'alumni' : 'guild',
      primaryCharacterId: m.primaryCharacterId || null,
      graduatedAt: m.graduatedAt || null,
    });
    if (m.primaryCharacterId) {
      primaryByAccountId.set(m.accountId, m.primaryCharacterId);
    }
  }

  const rosterIdSet = new Set();
  const rosterNormSet = new Set();
  for (const m of baseRoster) {
    if (m.id) rosterIdSet.add(m.id);
    const n = normalize(m.name);
    if (n) rosterNormSet.add(n);
  }

  // Group all verified account_characters by accountId (both in-guild and graduated/out-of-guild)
  const acctCharsByAccountId = new Map();
  for (const ac of accountCharacters || []) {
    if (!ac?.accountId || !ac?.name || ac.verified === false) continue;
    const list = acctCharsByAccountId.get(ac.accountId) ?? [];
    list.push(ac);
    acctCharsByAccountId.set(ac.accountId, list);
  }

  // Compute honor stats for graduated/off-roster verified characters so their points stay in account rollups
  const offRosterById = new Map();
  const offRosterByAccountId = new Map();
  for (const [acctId, chars] of acctCharsByAccountId.entries()) {
    if (!membershipByAccountId.has(acctId)) continue;
    const offList = [];
    for (const ac of chars) {
      const norm = normalize(ac.name);
      if ((ac.id && rosterIdSet.has(ac.id)) || (norm && rosterNormSet.has(norm))) continue;
      const comm = commendationStats(ac.id, ac.name) ?? { count: 0, points: 0 };
      const don = donationStats(norm) ?? { count: 0, copperBig: 0n };
      const man = manualContribStats(ac.id, norm) ?? { count: 0, copperBig: 0n };
      const rawTotalBig = BigInt(don.copperBig || 0n) + BigInt(man.copperBig || 0n);
      const totalBig = rawTotalBig > 0n ? rawTotalBig : 0n;
      const wStats = typeof withdrawStats === 'function' ? (withdrawStats(norm) ?? { count: 0, copperBig: 0n }) : null;
      const wCopperBig = wStats ? BigInt(wStats.copperBig || 0n) : 0n;
      const netBig = wStats ? totalBig - wCopperBig : null;
      const donPts = donationHonorPoints(totalBig);
      const rep = reputationStanding((comm.points || 0) + donPts);
      const entry = {
        id: ac.id,
        name: ac.name,
        realm: ac.realm || guildRealm,
        region: ac.region || 'us',
        ruleset: ac.ruleset ?? null,
        level: ac.level ?? null,
        className: ac.className ?? null,
        raceName: ac.raceName ?? null,
        faction: ac.faction ?? null,
        guildName: ac.guildName ?? null,
        guildSlug: ac.guildSlug ?? null,
        guildId: ac.guildId ?? null,
        guildRank: 'Graduate',
        guildRankIndex: null,
        isGraduate: true,
        membershipStatus: 'alumni',
        currentGuildName: ac.guildName ?? null,
        graduatedAt: membershipByAccountId.get(acctId)?.graduatedAt ?? null,
        avatarUrl: ac.avatarUrl ?? null,
        renderUrl: ac.renderUrl ?? null,
        verified: true,
        isMain: Boolean(ac.isMain),
        isBankAlt: false,
        online: false,
        zone: null,
        titles: Array.isArray(ac.titles) ? ac.titles : [],
        commendationCount: comm.count || 0,
        helpingPoints: comm.points || 0,
        donationPoints: donPts,
        reputationCount: rep.count,
        reputation: rep,
        donationCount: (don.count || 0) + (man.count || 0),
        donatedCopper: clampSafeInt(totalBig),
        donatedFormatted: formatCopper(totalBig),
        manualContributionCopper: clampSafeInt(man.copperBig || 0n),
        ...(wStats ? {
          withdrawnCount: wStats.count || 0,
          withdrawnCopper: clampSafeInt(wCopperBig),
          withdrawnFormatted: formatCopper(wCopperBig),
          netContributionCopper: clampSafeInt(netBig),
          netContributionFormatted: signedFormatter(netBig),
        } : {}),
        professions: Array.isArray(ac.professions) ? ac.professions : [],
        updatedAt: ac.updatedAt ?? null,
        _ownerAccountId: acctId,
        _rawDonationCopperBig: rawTotalBig,
      };
      offList.push(entry);
      if (entry.id) offRosterById.set(entry.id, entry);
    }
    if (offList.length) {
      offRosterByAccountId.set(acctId, offList);
    }
  }

  // Build visible Graduate entries:
  // 1) Designated primary character of any active member/alumni that is no longer on the live guild roster.
  // 2) For pure alumni accounts with no designated primary (or primary not found), their highest-level verified character.
  // 3) Any graduated character that holds direct commendations/honor so their profile and history stay reachable.
  const graduateEntries = [];
  const graduateAddedIds = new Set();
  for (const [acctId, mem] of membershipByAccountId.entries()) {
    const offList = offRosterByAccountId.get(acctId) ?? [];
    if (!offList.length) continue;

    const addGrad = (entry) => {
      if (!entry || graduateAddedIds.has(entry.id)) return;
      graduateAddedIds.add(entry.id);
      graduateEntries.push(entry);
    };

    const primaryOff = mem.primaryCharacterId
      ? offList.find(c => c.id === mem.primaryCharacterId) ?? null
      : null;
    if (primaryOff) {
      addGrad(primaryOff);
    } else if (mem.membershipStatus === 'alumni') {
      const best = [...offList].sort((a, b) => (b.level ?? 0) - (a.level ?? 0) || a.name.localeCompare(b.name))[0];
      addGrad(best);
    }
    for (const c of offList) {
      if (c.reputationCount > 0 || c.commendationCount > 0 || (c.withdrawnCopper ?? 0) > 0 || (c.donatedCopper ?? 0) > 0) {
        addGrad(c);
      }
    }
  }

  const combinedRaw = [
    ...baseRoster.map(m => {
      const ownerAccountId = accountIdByCharId.get(m.id) ?? accountIdByCharNorm.get(normalize(m.name)) ?? null;
      return {
        ...m,
        isGraduate: false,
        membershipStatus: 'guild',
        currentGuildName: null,
        _ownerAccountId: ownerAccountId,
      };
    }),
    ...graduateEntries,
  ];

  // Percentile quality classes across all visible community members
  const positiveDonations = combinedRaw.map(m => m.donatedCopper || 0).filter(v => v > 0);
  const positiveReps = combinedRaw.map(m => m.reputationCount || 0).filter(v => v > 0);
  const withQuality = combinedRaw.map(m => ({
    ...m,
    donatedQualityClass: percentileQualityClass(m.donatedCopper || 0, positiveDonations),
    reputationQualityClass: percentileQualityClass(m.reputationCount || 0, positiveReps),
  }));

  // Group visible entries + off-roster characters by accountId for primary/alt linking and account-wide rollups
  const visibleByAccount = new Map();
  for (const m of withQuality) {
    if (!m._ownerAccountId) continue;
    const list = visibleByAccount.get(m._ownerAccountId) ?? [];
    list.push(m);
    visibleByAccount.set(m._ownerAccountId, list);
  }

  // Resolve primary character per account (may be in-guild OR graduated!)
  const resolvedPrimaryByAccount = new Map();
  for (const [acctId, mem] of membershipByAccountId.entries()) {
    const visiblePeers = visibleByAccount.get(acctId) ?? [];
    const offPeers = offRosterByAccountId.get(acctId) ?? [];
    const allPeers = [...visiblePeers];
    for (const off of offPeers) {
      if (!allPeers.some(p => p.id === off.id)) allPeers.push(off);
    }
    let primaryPeer = mem.primaryCharacterId
      ? (allPeers.find(p => p.id === mem.primaryCharacterId) ?? null)
      : null;
    if (!primaryPeer && mem.membershipStatus === 'alumni' && allPeers.length) {
      primaryPeer = [...allPeers].sort((a, b) => (b.level ?? 0) - (a.level ?? 0) || a.name.localeCompare(b.name))[0];
    }
    if (primaryPeer) {
      resolvedPrimaryByAccount.set(acctId, primaryPeer);
    }
  }

  // Roll up honor & helping points by accountId (including ALL verified chars on the account, in-guild + graduated),
  // aggregating raw donation+manual copper before clamping/flooring to match getCharacterReputation().
  const rolledTotalsByKey = new Map();
  const seenRollupCharIds = new Set();

  const addToRollup = (key, entry) => {
    if (!key || !entry || entry.isBankAlt) return;
    if (entry.id && seenRollupCharIds.has(entry.id)) return;
    if (entry.id) seenRollupCharIds.add(entry.id);
    const prev = rolledTotalsByKey.get(key) ?? { helpingPoints: 0, fallbackDonationPoints: 0, rawDonationCopperBig: 0n, hasRawCopper: false };
    prev.helpingPoints += Number(entry.helpingPoints) || 0;
    if (typeof entry._rawDonationCopperBig === 'bigint') {
      prev.rawDonationCopperBig += entry._rawDonationCopperBig;
      prev.hasRawCopper = true;
    } else {
      prev.fallbackDonationPoints += Number(entry.donationPoints) || 0;
    }
    rolledTotalsByKey.set(key, prev);
  };

  for (const m of withQuality) {
    const key = m._ownerAccountId ? `account:${m._ownerAccountId}` : `char:${m.id}`;
    addToRollup(key, m);
  }
  for (const [acctId, offList] of offRosterByAccountId.entries()) {
    for (const off of offList) {
      addToRollup(`account:${acctId}`, off);
    }
  }

  const finalRepByKey = new Map();
  for (const [key, totals] of rolledTotalsByKey.entries()) {
    const clampedCopper = totals.rawDonationCopperBig > 0n ? totals.rawDonationCopperBig : 0n;
    const donPts = totals.hasRawCopper
      ? donationHonorPoints(clampedCopper) + totals.fallbackDonationPoints
      : totals.fallbackDonationPoints;
    finalRepByKey.set(key, totals.helpingPoints + donPts);
  }

  const badgePositiveReps = [...finalRepByKey.values()].filter(v => v > 0);
  const profileBadges = {};

  const roster = withQuality.map(({ _ownerAccountId, _rawDonationCopperBig, ...m }) => {
    const primaryPeer = _ownerAccountId ? (resolvedPrimaryByAccount.get(_ownerAccountId) ?? null) : null;
    const peers = _ownerAccountId ? (visibleByAccount.get(_ownerAccountId) ?? []) : [];
    const isGuildPrimary = Boolean(primaryPeer && primaryPeer.id === m.id);
    const alts = isGuildPrimary
      ? peers
          .filter(p => p.id !== m.id)
          .sort((a, b) => (b.level ?? 0) - (a.level ?? 0) || a.name.localeCompare(b.name))
          .map(p => ({
            id: p.id,
            name: p.name,
            level: p.level,
            className: p.className,
            guildRank: p.guildRank,
            guildRankIndex: p.guildRankIndex,
            isGraduate: Boolean(p.isGraduate),
          }))
      : [];
    const primaryCharacter = !isGuildPrimary && primaryPeer
      ? {
          id: primaryPeer.id,
          name: primaryPeer.name,
          level: primaryPeer.level,
          className: primaryPeer.className,
          isGraduate: Boolean(primaryPeer.isGraduate),
        }
      : null;
    const profilePlug = _ownerAccountId ? (plugByAccountId.get(_ownerAccountId) ?? null) : null;

    let profileBadge = null;
    if (!m.isBankAlt) {
      const rollupKey = _ownerAccountId ? `account:${_ownerAccountId}` : `char:${m.id}`;
      const totalRep = finalRepByKey.has(rollupKey) ? finalRepByKey.get(rollupKey) : (Number(m.reputationCount) || 0);
      const standingInfo = reputationStanding(totalRep);
      profileBadge = {
        rep: totalRep,
        repQualityClass: totalRep > 0 ? percentileQualityClass(totalRep, badgePositiveReps) : 'quality-poor',
        standing: standingInfo.label,
      };
      if (m.id) profileBadges[m.id] = profileBadge;
      const normKey = normalize(m.name);
      if (normKey) profileBadges[normKey] = profileBadge;
    }

    return {
      ...m,
      isGuildPrimary,
      alts,
      primaryCharacter,
      profilePlug,
      profileBadge,
      accountReputationCount: profileBadge ? profileBadge.rep : (Number(m.reputationCount) || 0),
      accountReputation: profileBadge ? reputationStanding(profileBadge.rep) : m.reputation,
    };
  });

  return {
    roster,
    graduates: roster.filter(m => m.isGraduate),
    guildRoster: roster.filter(m => !m.isGraduate),
    profileBadges,
    membersByAccount: visibleByAccount,
    resolvedPrimaryByAccount,
  };
}
