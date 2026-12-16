import assert from 'node:assert/strict';
import test from 'node:test';
import { buildCommunityRosterAndBadges } from '../src/server/alumni.mjs';

test('buildCommunityRosterAndBadges keeps graduated primary main linked to in-guild alt and rolls up account honor', () => {
  const baseRoster = [
    {
      id: 'char-alt',
      name: 'Lyra Alt',
      realm: 'Roleplay PvP',
      level: 18,
      className: 'Hunter',
      guildRank: 'Member',
      guildRankIndex: 2,
      isBankAlt: false,
      verified: true,
      titles: [],
      commendationCount: 1,
      helpingPoints: 5,
      donationPoints: 0,
      reputationCount: 5,
      reputation: { count: 5, standing: 'Friendly', label: 'Friendly (5)', tier: 'friendly' },
      donatedCopper: 0,
      donatedFormatted: '0c',
      netContributionCopper: -50000,
      professions: [],
    },
  ];
  const memberships = [
    {
      accountId: 'acct-lyra',
      role: 'member',
      membershipStatus: 'guild',
      primaryCharacterId: 'char-main',
      graduatedAt: null,
    },
  ];
  const accountCharacters = [
    {
      id: 'char-main',
      accountId: 'acct-lyra',
      name: 'Lyra Crafter',
      realm: 'Roleplay PvP',
      level: 60,
      className: 'Mage',
      guildName: 'Endgame Raid Guild',
      guildSlug: 'endgame-raid-guild',
      verified: true,
    },
    {
      id: 'char-alt',
      accountId: 'acct-lyra',
      name: 'Lyra Alt',
      realm: 'Roleplay PvP',
      level: 18,
      className: 'Hunter',
      guildName: 'Band of the Helping Hand',
      guildSlug: 'band-of-the-helping-hand',
      verified: true,
    },
  ];

  const { roster, graduates, guildRoster, profileBadges } = buildCommunityRosterAndBadges({
    baseRoster,
    memberships,
    accountCharacters,
    accountIdByCharId: new Map([['char-main', 'acct-lyra'], ['char-alt', 'acct-lyra']]),
    accountIdByCharNorm: new Map([['lyra crafter', 'acct-lyra'], ['lyra alt', 'acct-lyra']]),
    plugByAccountId: new Map([['acct-lyra', 'Happy to craft bags anytime!']]),
    commendationStats: (id) => (id === 'char-main' ? { count: 3, points: 30 } : { count: 1, points: 5 }),
    guildRealm: 'Roleplay PvP',
  });

  assert.equal(guildRoster.length, 1);
  assert.equal(graduates.length, 1);
  assert.equal(roster.length, 2);

  const grad = graduates[0];
  assert.equal(grad.name, 'Lyra Crafter');
  assert.equal(grad.isGraduate, true);
  assert.equal(grad.guildRank, 'Graduate');
  assert.equal(grad.currentGuildName, 'Endgame Raid Guild');
  assert.equal(grad.isGuildPrimary, true);
  assert.equal(grad.alts.length, 1);
  assert.equal(grad.alts[0].name, 'Lyra Alt');
  assert.equal(grad.profilePlug, 'Happy to craft bags anytime!');
  assert.equal(grad.accountReputationCount, 35);

  const alt = guildRoster[0];
  assert.equal(alt.name, 'Lyra Alt');
  assert.equal(alt.primaryCharacter?.name, 'Lyra Crafter');
  assert.equal(alt.primaryCharacter?.isGraduate, true);
  assert.equal(alt.accountReputationCount, 35);

  // Member-facing badges expose honor standing only — never gold or negative net debt
  assert.equal(profileBadges['char-alt'].rep, 35);
  assert.equal(profileBadges['char-main'].rep, 35);
  assert.equal(profileBadges['char-alt'].standing, 'Honored (35)');
  assert.equal('net' in profileBadges['char-alt'], false);
  assert.equal('netNeg' in profileBadges['char-alt'], false);
  assert.equal('donated' in profileBadges['char-alt'], false);
});

test('buildCommunityRosterAndBadges surfaces full alumni account with no in-guild alts', () => {
  const { roster, graduates, guildRoster, profileBadges } = buildCommunityRosterAndBadges({
    baseRoster: [],
    memberships: [
      {
        accountId: 'acct-grad',
        role: 'member',
        membershipStatus: 'alumni',
        primaryCharacterId: null,
        graduatedAt: '2026-12-16T12:00:00.000Z',
      },
    ],
    accountCharacters: [
      {
        id: 'grad-60',
        accountId: 'acct-grad',
        name: 'Aeloria',
        realm: 'Roleplay PvP',
        level: 60,
        className: 'Paladin',
        guildName: 'Silver Hand Raiders',
        verified: true,
      },
      {
        id: 'grad-22',
        accountId: 'acct-grad',
        name: 'Aelorialt',
        realm: 'Roleplay PvP',
        level: 22,
        className: 'Priest',
        guildName: 'Silver Hand Raiders',
        verified: true,
      },
    ],
    commendationStats: (id) => (id === 'grad-60' ? { count: 2, points: 12 } : { count: 1, points: 3 }),
  });

  assert.equal(guildRoster.length, 0);
  assert.equal(graduates.length, 2);
  assert.equal(roster.length, 2);
  const main = graduates.find(g => g.id === 'grad-60');
  assert.ok(main);
  assert.equal(main.isGuildPrimary, true);
  assert.equal(main.accountReputationCount, 15);
  assert.equal(profileBadges['grad-60'].rep, 15);
  assert.equal(profileBadges['grad-22'].rep, 15);
});
