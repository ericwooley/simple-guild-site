import test from 'node:test';
import assert from 'node:assert/strict';
import { buildActivityHighlights, buildCombinedGuildUpdateMessages, buildGuildChatHighlights, buildGuildLeaderboardMessages, sanitizeProfilePlug, tokenizePlugText } from '../src/server/activityHighlights.mjs';
import { guildBankHistoryToBankLog, reconcileNewGuildBankEntries } from '../src/server/guildBankHistory.mjs';

test('sanitizeProfilePlug normalizes whitespace and enforces 160-char cap', () => {
  assert.equal(sanitizeProfilePlug('  Free bags!\n\tWhisper me  '), 'Free bags! Whisper me');
  assert.equal(sanitizeProfilePlug('a'.repeat(200)).length, 160);
});

test('tokenizePlugText safely splits URLs from plain text and strips trailing punctuation', () => {
  const tokens = tokenizePlugText('Check out https://twitch.tv/omaroon, free crafts!');
  assert.deepEqual(tokens, [
    { type: 'text', value: 'Check out ' },
    { type: 'link', value: 'https://twitch.tv/omaroon', href: 'https://twitch.tv/omaroon' },
    { type: 'text', value: ',' },
    { type: 'text', value: ' free crafts!' },
  ]);
  // Non-http schemes remain plain text
  const jsTokens = tokenizePlugText('javascript:alert(1)');
  assert.deepEqual(jsTokens, [{ type: 'text', value: 'javascript:alert(1)' }]);
});

test('buildActivityHighlights summarizes helpers and recent thank-you notes without donor gold rankings', () => {
  const now = Date.parse('2026-11-28T20:00:00Z');
  const feed = [
    {
      kind: 'commendation',
      authorName: 'Stranger',
      recipients: [{ characterName: 'Lyra Crafter' }],
      message: 'Crafted me a bag in Orgrimmar!',
      createdAt: '2026-11-28T18:00:00Z',
    },
    {
      kind: 'donation',
      actorName: 'Roldand Redwater',
      totalVendorCopper: 15000,
      createdAt: '2026-11-28T17:00:00Z',
    },
    {
      kind: 'donation',
      actorName: 'Alliance Auction House',
      totalVendorCopper: 999999,
      createdAt: '2026-11-28T17:00:00Z',
    },
    {
      kind: 'commendation',
      authorName: 'OldPlayer',
      recipients: [{ characterName: 'OldHelper' }],
      message: 'Long ago',
      createdAt: '2026-10-01T12:00:00Z',
    },
  ];

  const out = buildActivityHighlights(feed, {
    guildName: 'Band of the Helping Hand',
    days: 7,
    nowMs: now,
    formatCopper: (c) => `${Math.floor(c / 10000)}g ${Math.floor((c % 10000) / 100)}s`,
  });
  assert.match(out, /Band of the Helping Hand — Activity Highlights \(Last 7 days\)/);
  assert.match(out, /Helping hands: 1 thank-you note/);
  assert.match(out, /Guild bank support: 1 contribution/);
  assert.match(out, /Lyra Crafter — 1 thank-you/);
  assert.match(out, /Stranger thanked Lyra Crafter: "Crafted me a bag in Orgrimmar!"/);
  assert.doesNotMatch(out, /Top Donors/);
  assert.doesNotMatch(out, /1g 50s/);
  assert.doesNotMatch(out, /Alliance Auction House/);
  assert.doesNotMatch(out, /OldHelper/);
});

test('buildGuildChatHighlights splits long recaps into <=255-char single-line /g messages', () => {
  const now = Date.parse('2026-11-28T20:00:00Z');
  const feed = Array.from({ length: 6 }, (_, i) => ({
    kind: 'commendation',
    authorName: `Traveler${i + 1}`,
    recipients: [{ characterName: `Helper${i + 1}` }],
    message: `Thank you so much for crafting my gear and running Deadmines with me #${i + 1}!`,
    createdAt: new Date(now - i * 3600 * 1000).toISOString(),
  }));
  const messages = buildGuildChatHighlights(feed, { days: 7, nowMs: now });
  assert.ok(messages.length >= 2, 'Expected multiple /g chat chunks');
  for (const msg of messages) {
    assert.match(msg, /^\/g /);
    assert.ok(!msg.includes('\n'), 'No newlines allowed in WoW chat');
    assert.ok(!msg.includes('|'), 'No pipe escape characters allowed in WoW chat');
    assert.ok(msg.length <= 255, `Chunk exceeded 255 chars: ${msg.length}`);
  }
});

test('buildGuildChatHighlights attaches prefix and postfix messages within WoW chat limits', () => {
  const now = Date.parse('2026-11-28T20:00:00Z');
  const feed = [{
    kind: 'commendation',
    authorName: 'Traveler1',
    recipients: [{ characterName: 'Helper1' }],
    message: 'Thanks for the bags!',
    createdAt: new Date(now - 3600 * 1000).toISOString(),
  }];
  const messages = buildGuildChatHighlights(feed, {
    days: 7,
    nowMs: now,
    prefixMessage: 'Greetings guild!',
    postfixMessage: 'Visit bandofthehelpinghand.com to thank guildmates!',
  });
  const combined = messages.join(' ');
  assert.ok(combined.includes('Greetings guild!'));
  assert.ok(combined.includes('Visit bandofthehelpinghand.com to thank guildmates!'));
  assert.ok(combined.indexOf('Greetings guild!') < combined.indexOf('[7d Recap]'));
  assert.ok(combined.indexOf('Visit bandofthehelpinghand.com') > combined.indexOf('Thanks for the bags!'));
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }
});

test('buildGuildChatHighlights includes bank gold status, AH asset estimate, and items over liquidation age', () => {
  const now = Date.parse('2026-12-02T18:00:00Z');
  const twoHoursAgo = new Date(now - 2 * 3600 * 1000).toISOString();
  const tenDaysAgo = new Date(now - 10 * 86400 * 1000).toISOString();
  const twoDaysAgo = new Date(now - 2 * 86400 * 1000).toISOString();
  const messages = buildCombinedGuildUpdateMessages({
    activityFeed: [],
    roster: [],
    days: 7,
    nowMs: now,
    includeRecap: false,
    includeLeaderboard: false,
    includeBank: true,
    includeLiquidation: true,
    liquidationDays: 7,
    liquidationExcludedItemIds: [2592],
    formatCopper: (c) => `${Math.floor(c / 10000)}g`,
    bankAnalytics: {
      summary: {
        hasCashData: true,
        cashCopper: 420000,
        cashSources: [
          { label: 'vault', copper: 300000 },
          { label: 'Linda Helpinghand', copper: 120000 },
        ],
        itemValueCopper: 1250000,
        ahPricedUnique: 14,
        ahObservedAt: twoHoursAgo,
        uniqueItems: 18,
      },
    },
    bank: [
      { itemId: 1001, name: 'Green Iron Hauberk', itemClass: 'Armor', requiredLevel: 24, inBankSince: tenDaysAgo },
      { itemId: 1002, name: 'Wicked Dagger', itemClass: 'Weapon', requiredLevel: 19, inBankSince: tenDaysAgo },
      { itemId: 1003, name: 'Fresh Sword', itemClass: 'Weapon', requiredLevel: 15, inBankSince: twoDaysAgo },
      { itemId: 2592, name: 'Wool Cloth', itemClass: 'Trade Goods', requiredLevel: 0, inBankSince: tenDaysAgo },
    ],
  });
  const combined = messages.join(' ');
  assert.ok(
    combined.includes('Guild bank: ~167g est. total (42g gold [30g vault, 12g Linda Helpinghand] + ~125g est. assets at AH prices, scanned 2h ago; 18 unique)'),
    `Unexpected bank treasury line: ${combined}`
  );
  assert.ok(combined.includes('Claim before liquidation (7d+ in bank, 2):'));
  assert.ok(combined.includes('Green Iron Hauberk (Lv24)'));
  assert.ok(combined.includes('Wicked Dagger (Lv19)'));
  assert.ok(!combined.includes('10d'), 'Should not repeat per-item age in liquidation line');
  assert.ok(!combined.includes('Fresh Sword'), 'Should exclude items under threshold');
  assert.ok(!combined.includes('Wool Cloth'), 'Should exclude items in liquidationExcludedItemIds');
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }

  // Without ahObservedAt timestamp, still labels as last AH scan; vendor-only falls back cleanly
  const noScanTs = buildCombinedGuildUpdateMessages({
    includeRecap: false,
    includeQuotes: false,
    includeLeaderboard: false,
    includeLiquidation: false,
    includeBank: true,
    bankAnalytics: { summary: { hasCashData: true, cashCopper: 280000, itemValueCopper: 100000, uniqueItems: 46 } },
  });
  assert.equal(noScanTs[0], '/g Guild bank: ~38g est. total (28g gold + ~10g est. assets at last AH scan; 46 unique)');

  const vendorOnly = buildCombinedGuildUpdateMessages({
    includeRecap: false,
    includeQuotes: false,
    includeLeaderboard: false,
    includeLiquidation: false,
    includeBank: true,
    bankAnalytics: { summary: { hasCashData: true, cashCopper: 280000, itemValueCopper: 100000, ahPricedUnique: 0, ahObservedAt: null, uniqueItems: 46 } },
  });
  assert.equal(vendorOnly[0], '/g Guild bank: ~38g est. total (28g gold + ~10g est. assets at vendor value; 46 unique)');
});

test('buildGuildLeaderboardMessages rolls up alt honor into primary without competitive ranks or gold donor totals', () => {
  const roster = [
    { id: '1', name: 'Omaron Skyflame', primaryCharacter: null, reputationCount: 200, reputation: { label: 'Friendly' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 1000000 },
    { id: '2', name: 'Linda Helpinghand', primaryCharacter: { id: '1', name: 'Omaron Skyflame' }, reputationCount: 85, reputation: { label: 'Neutral' }, commendationCount: 2, helpingPoints: 30, donatedCopper: 350000 },
    { id: '3', name: 'Eowyn Strider', primaryCharacter: null, reputationCount: 120, reputation: { label: 'Friendly' }, commendationCount: 3, helpingPoints: 45, donatedCopper: 22000 },
    { id: '4', name: 'Mortull Coil', primaryCharacter: null, reputationCount: 95, reputation: { label: 'Friendly' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 118000 },
    { id: '5', name: 'Aspen Pemberton', primaryCharacter: null, reputationCount: 80, reputation: { label: 'Friendly' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 50000 },
    { id: '6', name: 'Farawynn Stormshadow', primaryCharacter: null, reputationCount: 70, reputation: { label: 'Friendly' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 40000 },
  ];
  const messages = buildGuildLeaderboardMessages(roster, { formatCopper: (c) => `${Math.floor(c / 10000)}g` });
  const combined = messages.join(' ');
  assert.ok(combined.includes('[Helpful Members] Standing: Omaron Skyflame (Exalted, 285)'), 'Should roll alt rep into primary without competitive rank numbers');
  assert.ok(!combined.includes('#1'), 'Should omit competitive #1 ranking numbers');
  assert.ok(!combined.includes('Top Donors'), 'Should omit competitive Top Donors gold rankings');
  assert.ok(!combined.includes('135g'), 'Should not include individual gold totals');
  assert.ok(!combined.includes('285 pts'), 'Should not duplicate rep number');
  assert.ok(combined.includes('Farawynn Stormshadow'), 'Should include 5th recognized member without truncating');
  assert.ok(!combined.includes('Linda Helpinghand'), 'Should not list linked alt separately');

  // Bank alts marked isBankAlt should never be rolled into primary totals
  const withBankAlt = [
    ...roster,
    { id: '99', name: 'Bank Mule', isBankAlt: true, primaryCharacter: { id: '1', name: 'Omaron Skyflame' }, reputationCount: 500, commendationCount: 10, helpingPoints: 150, donatedCopper: 9000000 },
  ];
  const bankAltCombined = buildGuildLeaderboardMessages(withBankAlt).join(' ');
  assert.ok(bankAltCombined.includes('Omaron Skyflame (Exalted, 285)'), 'Should ignore isBankAlt rep');
  assert.ok(!bankAltCombined.includes('Top Donors'), 'Should ignore donor totals');
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }
});

test('reconcileNewGuildBankEntries deduplicates overlapping captures across hour boundaries while keeping distinct identical deposits', () => {
  const prevObs = 1796241900; // :25
  const nextObs = 1796242500; // :35
  const prevEntries = [
    { type: 'deposit', actor: 'Aspen', itemId: 2589, count: 20, ageSeconds: 3600 },
    { type: 'deposit', actor: 'Aspen', itemId: 2589, count: 20, ageSeconds: 3600 },
  ];
  // Same two deposits rescanned 10 min later + 1 new deposit at the tail
  const nextEntries = [
    { type: 'deposit', actor: 'Aspen', itemId: 2589, count: 20, ageSeconds: 3600 },
    { type: 'deposit', actor: 'Aspen', itemId: 2589, count: 20, ageSeconds: 3600 },
    { type: 'deposit', actor: 'Celene', itemId: 4245, count: 1, ageSeconds: 0 },
  ];
  const added = reconcileNewGuildBankEntries(prevObs, prevEntries, nextObs, nextEntries);
  assert.equal(added.length, 1);
  assert.equal(added[0].actor, 'Celene');
  assert.equal(added[0].itemId, 4245);

  // Exact rescan with no new entries returns empty
  const none = reconcileNewGuildBankEntries(prevObs, prevEntries, nextObs, prevEntries);
  assert.equal(none.length, 0);
});

test('buildCombinedGuildUpdateMessages wraps recap + separator + leaderboard with prefix and postfix', () => {
  const now = Date.parse('2026-12-02T20:00:00Z');
  const feed = [{
    kind: 'commendation',
    authorName: 'Traveler',
    recipients: [{ characterName: 'Eowyn' }],
    message: 'Thanks for the help!',
    createdAt: new Date(now - 3600 * 1000).toISOString(),
  }];
  const roster = [
    { id: '1', name: 'Omaron', primaryCharacter: null, reputationCount: 285, reputation: { label: 'Exalted' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 1350000 },
  ];
  const messages = buildCombinedGuildUpdateMessages({
    activityFeed: feed,
    roster,
    days: 7,
    nowMs: now,
    prefixMessage: 'Guild Update!',
    postfixMessage: 'Check bandofthehelpinghand.com!',
    formatCopper: (c) => `${Math.floor(c / 10000)}g`,
  });
  assert.equal(messages[0], '/g Guild Update!');
  assert.ok(messages.includes('/g --- === ---'), 'Should include visual separator between recap and leaderboard');
  assert.equal(messages[messages.length - 1], '/g Check bandofthehelpinghand.com!');
  const sepIdx = messages.indexOf('/g --- === ---');
  assert.ok(messages.slice(1, sepIdx).join(' ').includes('[7d Recap]'));
  assert.ok(messages.slice(sepIdx + 1, -1).join(' ').includes('[Helpful Members]'));
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }
});

test('buildCombinedGuildUpdateMessages lists all liquidation items across multiple lines without +N more truncation', () => {
  const nowMs = Date.parse('2026-04-20T12:00:00Z');
  const bank = Array.from({ length: 14 }, (_, idx) => ({
    itemId: 5000 + idx,
    name: `Aged Guild Relic ${idx + 1}`,
    itemClass: 'Armor',
    requiredLevel: 20 + idx,
    inBankSince: '2026-04-05T12:00:00Z',
  }));
  const messages = buildCombinedGuildUpdateMessages({
    activityFeed: [],
    roster: [],
    nowMs,
    bank,
    includePrefix: false,
    includeRecap: false,
    includeBank: false,
    includeLiquidation: true,
    liquidationDays: 7,
    includeLeaderboard: false,
    includePostfix: false,
  });

  assert.ok(messages.length >= 2, `Expected liquidation list to wrap onto multiple lines, got ${messages.length}`);
  const joined = messages.join('\n');
  assert.ok(!joined.includes('more)'), 'Should not truncate liquidation items with (+N more)');
  assert.ok(messages[0].includes('Claim before liquidation (7d+ in bank, 14):'));
  assert.ok(messages[1].includes('Liquidation (cont):'));
  for (let i = 1; i <= 14; i++) {
    assert.ok(joined.includes(`Aged Guild Relic ${i} (Lv${19 + i})`), `Missing item ${i}`);
  }
  for (const msg of messages) {
    assert.ok(msg.length <= 255);
  }
});

test('guildBankHistory money log (tabId 0) deduplicates overlapping captures and converts to bankLog money entries', () => {
  const prevObs = 1796241900;
  const nextObs = 1796242500;
  const prevMoney = [
    { type: 'money-deposit', actor: 'Omaron Skyflame', moneyCopper: 500000, count: 0, ageSeconds: 3600 },
  ];
  const nextMoney = [
    { type: 'money-deposit', actor: 'Omaron Skyflame', moneyCopper: 500000, count: 0, ageSeconds: 3600 },
    { type: 'money-deposit', actor: 'Mortull Coil', moneyCopper: 250000, count: 0, ageSeconds: 0 },
    { type: 'money-withdraw', actor: 'Aspen Pemberton', moneyCopper: 50000, count: 0, ageSeconds: 0 },
  ];
  const added = reconcileNewGuildBankEntries(prevObs, prevMoney, nextObs, nextMoney);
  assert.equal(added.length, 2);
  const bankLog = guildBankHistoryToBankLog([{ tabId: 0, observedAt: nextObs, entries: added }]);
  assert.equal(bankLog.length, 2);
  assert.equal(bankLog[0].type, 'money-deposit');
  assert.equal(bankLog[0].bankName, 'Guild Bank');
  assert.equal(bankLog[0].from, 'Mortull Coil');
  assert.equal(bankLog[0].moneyCopper, 250000);
  assert.equal(bankLog[1].type, 'money-withdraw');
  assert.equal(bankLog[1].to, 'Aspen Pemberton');
  assert.equal(bankLog[1].moneyCopper, 50000);
});
