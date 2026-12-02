import test from 'node:test';
import assert from 'node:assert/strict';
import { buildActivityHighlights, buildGuildChatHighlights, buildGuildLeaderboardMessages, sanitizeProfilePlug, tokenizePlugText } from '../src/server/activityHighlights.mjs';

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

test('buildActivityHighlights summarizes helpers, donors, and recent thank-you notes', () => {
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
  assert.match(out, /Guild bank donations: 1 donation \(1g 50s\)/);
  assert.match(out, /Lyra Crafter — 1 thank-you/);
  assert.match(out, /Roldand Redwater — 1g 50s/);
  assert.match(out, /Stranger thanked Lyra Crafter: "Crafted me a bag in Orgrimmar!"/);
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

test('buildGuildChatHighlights includes bank gold status and equipment in bank 7d+', () => {
  const now = Date.parse('2026-12-02T18:00:00Z');
  const tenDaysAgo = new Date(now - 10 * 86400 * 1000).toISOString();
  const twoDaysAgo = new Date(now - 2 * 86400 * 1000).toISOString();
  const messages = buildGuildChatHighlights([], {
    days: 7,
    nowMs: now,
    formatCopper: (c) => `${Math.floor(c / 10000)}g`,
    bankAnalytics: {
      summary: {
        hasCashData: true,
        cashCopper: 420000,
        itemValueCopper: 1250000,
        uniqueItems: 18,
      },
    },
    bank: [
      { name: 'Green Iron Hauberk', itemClass: 'Armor', requiredLevel: 24, inBankSince: tenDaysAgo },
      { name: 'Wicked Dagger', itemClass: 'Weapon', requiredLevel: 19, inBankSince: tenDaysAgo },
      { name: 'Fresh Sword', itemClass: 'Weapon', requiredLevel: 15, inBankSince: twoDaysAgo },
      { name: 'Wool Cloth', itemClass: 'Trade Goods', requiredLevel: 0, inBankSince: tenDaysAgo },
    ],
  });
  const combined = messages.join(' ');
  assert.ok(combined.includes('Guild bank: 42g gold, 125g in items, 18 unique'));
  assert.ok(combined.includes('Gear 7d+ in bank (2):'));
  assert.ok(combined.includes('Green Iron Hauberk (Lv24, 10d)'));
  assert.ok(combined.includes('Wicked Dagger (Lv19, 10d)'));
  assert.ok(!combined.includes('Fresh Sword'), 'Should exclude gear under 7 days');
  assert.ok(!combined.includes('Wool Cloth'), 'Should exclude non-equipment items');
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }
});

test('buildGuildLeaderboardMessages ranks primaries by reputation, helpers, and donors within WoW limits', () => {
  const roster = [
    { name: 'Omaron', primaryCharacter: null, reputationCount: 285, reputation: { label: 'Honored' }, commendationCount: 1, helpingPoints: 15, donatedCopper: 1350000 },
    { name: 'Linda', primaryCharacter: { id: '1', name: 'Omaron' }, reputationCount: 285, reputation: { label: 'Honored' }, commendationCount: 0, helpingPoints: 0, donatedCopper: 1350000 },
    { name: 'Eowyn', primaryCharacter: null, reputationCount: 120, reputation: { label: 'Friendly' }, commendationCount: 3, helpingPoints: 45, donatedCopper: 22000 },
    { name: 'Mortull', primaryCharacter: null, reputationCount: 95, reputation: { label: 'Friendly' }, commendationCount: 0, helpingPoints: 0, donatedCopper: 118000 },
  ];
  const messages = buildGuildLeaderboardMessages(roster, { formatCopper: (c) => `${Math.floor(c / 10000)}g` });
  const combined = messages.join(' ');
  assert.ok(combined.includes('[Guild Leaderboard] Top Reputation: #1 Omaron (Honored, 285 pts), #2 Eowyn (Friendly, 120 pts), #3 Mortull (Friendly, 95 pts)'));
  assert.ok(combined.includes('Top Helpers: #1 Eowyn (3 thanks), #2 Omaron (1 thank)'));
  assert.ok(combined.includes('Top Donors: #1 Omaron (135g), #2 Mortull (11g), #3 Eowyn (2g)'));
  assert.ok(!combined.includes('Linda'), 'Should exclude linked alts from leaderboard');
  for (const msg of messages) {
    assert.ok(!msg.includes('|'));
    assert.ok(msg.length <= 255);
  }
});
