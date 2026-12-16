import assert from 'node:assert/strict';
import test from 'node:test';
import { computePendingMemberPromotions, resolveMemberPromotionRanks } from '../src/server/promotions.mjs';

const STANDARD_RANKS = [
  { rankIndex: 0, name: 'Guild Master' },
  { rankIndex: 1, name: 'Officer' },
  { rankIndex: 2, name: 'Veteran' },
  { rankIndex: 3, name: 'Member' },
  { rankIndex: 4, name: 'Initiate' },
];

test('resolveMemberPromotionRanks finds explicit Member and Initiate ranks', () => {
  const rule = resolveMemberPromotionRanks(STANDARD_RANKS, []);
  assert.deepEqual(rule, {
    targetRankIndex: 3,
    targetRankName: 'Member',
    initiateRankIndex: 4,
  });
});

test('resolveMemberPromotionRanks falls back to one step above Initiate when Member is named differently', () => {
  const rule = resolveMemberPromotionRanks([
    { rankIndex: 0, name: 'Guild Master' },
    { rankIndex: 1, name: 'Officer' },
    { rankIndex: 2, name: 'Helper' },
    { rankIndex: 3, name: 'Initiate' },
  ]);
  assert.deepEqual(rule, {
    targetRankIndex: 2,
    targetRankName: 'Helper',
    initiateRankIndex: 3,
  });
});

test('computePendingMemberPromotions promotes qualifying Lv 30+ main and all in-guild initiate alts', () => {
  const roster = [
    { id: 'c1', name: 'Aldric', level: 30, className: 'Paladin', guildRank: 'Initiate', guildRankIndex: 4 },
    { id: 'c2', name: 'Aldricalt', level: 12, className: 'Mage', guildRank: 'Initiate', guildRankIndex: 4 },
    { id: 'c3', name: 'Aldricbank', level: 5, className: 'Warrior', guildRank: 'Member', guildRankIndex: 3 },
    { id: 'c4', name: 'Underthirty', level: 29, className: 'Hunter', guildRank: 'Initiate', guildRankIndex: 4 },
    { id: 'c5', name: 'Neverlogged', level: 45, className: 'Rogue', guildRank: 'Initiate', guildRankIndex: 4 },
  ];
  const accounts = [
    {
      id: 'a1',
      hasSignedIn: true,
      primaryCharacterId: 'c1',
      characters: [
        { id: 'c1', name: 'Aldric', level: 30, verified: true },
        { id: 'c2', name: 'Aldricalt', level: 12, verified: true },
        { id: 'c3', name: 'Aldricbank', level: 5, verified: true },
      ],
    },
    {
      id: 'a2',
      hasSignedIn: true,
      primaryCharacterId: 'c4',
      characters: [{ id: 'c4', name: 'Underthirty', level: 29, verified: true }],
    },
    {
      id: 'a3',
      hasSignedIn: false,
      primaryCharacterId: 'c5',
      characters: [{ id: 'c5', name: 'Neverlogged', level: 45, verified: true }],
    },
  ];

  const pending = computePendingMemberPromotions({ ranks: STANDARD_RANKS, roster, accounts });
  assert.equal(pending.length, 2);
  assert.deepEqual(
    pending.map(p => ({ name: p.name, isAlt: p.isAlt, mainName: p.mainName, mainLevel: p.mainLevel, targetRank: p.targetRank, targetRankIndex: p.targetRankIndex })),
    [
      { name: 'Aldric', isAlt: false, mainName: 'Aldric', mainLevel: 30, targetRank: 'Member', targetRankIndex: 3 },
      { name: 'Aldricalt', isAlt: true, mainName: 'Aldric', mainLevel: 30, targetRank: 'Member', targetRankIndex: 3 },
    ]
  );
});

test('computePendingMemberPromotions qualifies an in-guild initiate alt via a graduated out-of-guild Lv 60 main', () => {
  const roster = [
    { id: 'alt1', name: 'Tinyhelper', level: 14, className: 'Priest', guildRank: 'Initiate', guildRankIndex: 4 },
  ];
  const accounts = [
    {
      id: 'grad1',
      hasSignedIn: true,
      primaryCharacterId: null,
      characters: [
        { id: 'main60', name: 'Graduatedmain', level: 60, verified: true },
        { id: 'alt1', name: 'Tinyhelper', level: 14, verified: true },
      ],
    },
  ];

  const pending = computePendingMemberPromotions({ ranks: STANDARD_RANKS, roster, accounts });
  assert.equal(pending.length, 1);
  assert.equal(pending[0].name, 'Tinyhelper');
  assert.equal(pending[0].isAlt, true);
  assert.equal(pending[0].mainName, 'Graduatedmain');
  assert.equal(pending[0].mainLevel, 60);
});

test('computePendingMemberPromotions uses higher live roster level when account sync lags behind', () => {
  const roster = [
    { id: 'c1', name: 'Leveler', level: 31, className: 'Druid', guildRank: 'Initiate', guildRankIndex: 4 },
  ];
  const accounts = [
    {
      id: 'a1',
      hasSignedIn: true,
      primaryCharacterId: 'c1',
      characters: [{ id: 'c1', name: 'Leveler', level: 28, verified: true }],
    },
  ];

  const pending = computePendingMemberPromotions({ ranks: STANDARD_RANKS, roster, accounts });
  assert.equal(pending.length, 1);
  assert.equal(pending[0].mainLevel, 31);
  assert.equal(pending[0].level, 31);
});

test('computePendingMemberPromotions skips unverified characters and never targets Guild Master rank 0', () => {
  const roster = [
    { id: 'c1', name: 'Unverified', level: 40, guildRank: 'Initiate', guildRankIndex: 4 },
  ];
  const accounts = [
    {
      id: 'a1',
      hasSignedIn: true,
      primaryCharacterId: 'c1',
      characters: [{ id: 'c1', name: 'Unverified', level: 40, verified: false }],
    },
  ];
  assert.deepEqual(computePendingMemberPromotions({ ranks: STANDARD_RANKS, roster, accounts }), []);
  assert.deepEqual(
    computePendingMemberPromotions({
      ranks: [{ rankIndex: 0, name: 'Guild Master' }, { rankIndex: 1, name: 'Initiate' }],
      roster: [{ id: 'c2', name: 'Test', level: 40, guildRank: 'Initiate', guildRankIndex: 1 }],
      accounts: [{ id: 'a2', hasSignedIn: true, primaryCharacterId: 'c2', characters: [{ id: 'c2', name: 'Test', level: 40, verified: true }] }],
    }),
    []
  );
});
