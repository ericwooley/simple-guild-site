import { test, expect } from '@playwright/test';
import { spawn } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { getPool } from '../../src/server/db.mjs';
import { createMockBattleNetServer } from './mock-battlenet.mjs';

const E2E_PORT = 4398;
const BASE_URL = `http://127.0.0.1:${E2E_PORT}`;
const MAILPIT_API = 'http://127.0.0.1:8025/api/v1';

async function clearMailpit() {
  await fetch(`${MAILPIT_API}/messages`, { method: 'DELETE' });
}

async function waitForEmail({ to, subjectIncludes, timeoutMs = 15000 }) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    const res = await fetch(`${MAILPIT_API}/messages`);
    const data = await res.json();
    const match = (data.messages || []).find(m =>
      (m.To || []).some(t => t.Address?.toLowerCase() === to.toLowerCase()) &&
      (!subjectIncludes || (m.Subject || '').toLowerCase().includes(subjectIncludes.toLowerCase()))
    );
    if (match) {
      const fullRes = await fetch(`${MAILPIT_API}/message/${match.ID}`);
      return fullRes.json();
    }
    await new Promise(r => setTimeout(r, 250));
  }
  throw new Error(`Timed out waiting for email to ${to} (${subjectIncludes || 'any'}) in Mailpit`);
}

async function waitForServer(url, timeoutMs = 30000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const res = await fetch(`${url}/login`);
      if (res.status === 200) return;
    } catch {}
    await new Promise(r => setTimeout(r, 250));
  }
  throw new Error(`Timed out waiting for E2E Astro server at ${url}`);
}

async function cleanupE2EData() {
  const pool = getPool();
  const ids = ['bnet:900101', 'bnet:900102', 'bnet:900103'];
  await pool.query(`DELETE FROM sessions WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM sync_tokens WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM sync_uploads WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM account_notifications WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM memberships WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM account_characters WHERE account_id = ANY($1::text[])`, [ids]);
  await pool.query(`DELETE FROM guilds WHERE id IN ('bnet:us:e2e-test-guild','bnet:us:endgame-raid-guild','bnet:us:other-guild')`);
  await pool.query(`DELETE FROM accounts WHERE id = ANY($1::text[])`, [ids]);
}

async function uploadMockScoutSnapshot(gmPage, snapshot) {
  const syncRes = await gmPage.request.post(`${BASE_URL}/api/sync`, {
    headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
    data: JSON.stringify(snapshot),
  });
  if (syncRes.status() !== 200) {
    throw new Error(`Scout sync failed (${syncRes.status()}): ${await syncRes.text()}`);
  }
  return syncRes.json();
}

test.describe.serial('Alumni Charter & Non-Competitive Honor E2E (Mock Battle.net + Scout Syncs + Postgres + Mailpit)', () => {
  test.describe.configure({ timeout: 120000 });

  let mockBnet;
  let mockBnetUrl;
  let serverProc;
  let gmCtx;
  let gmPage;
  let memberCtx;
  let memberPage;

  test.beforeAll(async () => {
    await cleanupE2EData();
    await clearMailpit();

    mockBnet = createMockBattleNetServer();
    mockBnet.setCharacterLevel(9201, 60);
    mockBnetUrl = await mockBnet.start();

    let serverLogs = '';
    serverProc = spawn(
      'node',
      ['dist/server/entry.mjs'],
      {
        cwd: process.cwd(),
        env: {
          ...process.env,
          NODE_ENV: 'development',
          DISABLE_BACKGROUND_REFRESH: '1',
          HOST: '127.0.0.1',
          PORT: String(E2E_PORT),
          APP_ORIGIN: BASE_URL,
          BNET_CLIENT_ID: 'e2e-client-id',
          BNET_CLIENT_SECRET: 'e2e-client-secret',
          BNET_REDIRECT_URI: `${BASE_URL}/auth/callback`,
          BNET_REGION: 'us',
          BNET_GUILD_SLUG: 'e2e-test-guild',
          BNET_OAUTH_BASE: mockBnetUrl,
          BNET_API_BASE: mockBnetUrl,
          SMTP_HOST: '127.0.0.1',
          SMTP_PORT: '1025',
          SMTP_SECURE: 'false',
          SMTP_USER: '',
          SMTP_PASS: '',
          EMAIL_FROM: 'noreply@e2e.helpinghand.local',
        },
        stdio: ['ignore', 'pipe', 'pipe'],
      }
    );
    serverProc.stdout?.on('data', d => { serverLogs += d.toString(); });
    serverProc.stderr?.on('data', d => { const s = d.toString(); serverLogs += s; process.stderr.write(`[e2e-alumni-srv] ${s}`); });

    try {
      await waitForServer(BASE_URL, 30000);
    } catch (err) {
      throw new Error(`${err.message}\n--- Astro server logs ---\n${serverLogs.slice(-2000)}`);
    }
  });

  test.afterAll(async () => {
    if (memberCtx) await memberCtx.close().catch(() => {});
    if (gmCtx) await gmCtx.close().catch(() => {});
    if (serverProc && !serverProc.killed) serverProc.kill('SIGTERM');
    if (mockBnet) await mockBnet.stop();
    await cleanupE2EData();
    await clearMailpit();
  });

  async function signInAs(context, persona, { email = null, primaryName = null, startUrl = `${BASE_URL}/login` } = {}) {
    mockBnet.setPersona(persona);
    const page = await context.newPage();
    await page.goto(startUrl);
    await page.locator('input[name="terms"]').check();
    await page.locator('button[type="submit"]:has-text("Battle.net")').click();
    await page.waitForLoadState('domcontentloaded');

    const primaryDialog = page.locator('#primary-character-dialog');
    if (await primaryDialog.isVisible().catch(() => false)) {
      if (primaryName) {
        await primaryDialog.locator(`label:has-text("${primaryName}") input[type="radio"]`).check();
      }
      await Promise.all([
        page.waitForNavigation({ waitUntil: 'domcontentloaded' }),
        primaryDialog.locator('button[type="submit"]').click(),
      ]);
      await expect(primaryDialog).toBeHidden({ timeout: 10000 });
    }

    const emailDialog = page.locator('#email-notifications-dialog');
    if (await emailDialog.isVisible().catch(() => false)) {
      if (email) {
        await emailDialog.locator('input[name="email"]').fill(email);
        await emailDialog.locator('button[type="submit"]:has-text("Send verification link")').click();
        const verifyMsg = await waitForEmail({ to: email, subjectIncludes: 'Verify your email' });
        const linkMatch = verifyMsg.Text.match(/https?:\/\/[^\s]+\/auth\/verify-email\?token=[^\s]+/);
        expect(linkMatch).toBeTruthy();
        await page.goto(linkMatch[0]);
        await page.locator('form[method="POST"] button[type="submit"]').click();
        await expect(page.getByText('Your email address has been verified.')).toBeVisible();
      } else {
        await Promise.all([
          page.waitForNavigation({ waitUntil: 'domcontentloaded' }).catch(() => {}),
          emailDialog.locator('button[type="submit"]:has-text("No emails")').click(),
        ]);
        await expect(emailDialog).toBeHidden({ timeout: 10000 });
      }
    }
    return page;
  }

  test('1. Pre-graduation: negative net bank balance stays officer-only while members see honor-only badges', async ({ browser }) => {
    gmCtx = await browser.newContext();
    gmPage = await signInAs(gmCtx, 'gm', { primaryName: 'Grommash Leader' });

    memberCtx = await browser.newContext();
    memberPage = await signInAs(memberCtx, 'member', { email: 'member@e2e.local', primaryName: 'Lyra Crafter' });

    // Designate Grommash Bank on /guild-master
    await gmPage.goto(`${BASE_URL}/guild-master`);
    await gmPage.locator('#designated-banks textarea[name="bankNames"]').fill('Grommash Bank');
    await Promise.all([
      gmPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
      gmPage.locator('#designated-banks button[type="submit"]').click(),
    ]);

    // Upload mocked Scout SavedVariables snapshot with a small donation and a large withdrawal (negative net balance)
    const nowSec = Math.floor(Date.now() / 1000);
    await uploadMockScoutSnapshot(gmPage, {
      schemaVersion: 1,
      snapshotId: `e2e-alumni-1-${randomUUID()}`,
      capturedAt: nowSec,
      source: {
        addonVersion: '0.1.0',
        character: { name: 'Grommash Leader', realm: 'Roleplay PvP' },
        guild: { name: 'E2E Test Guild', realm: 'Roleplay PvP', region: 'us' },
      },
      roster: {
        complete: true,
        members: [
          { name: 'Grommash Leader', realm: 'Roleplay PvP', level: 60, className: 'Warrior', rankName: 'Guild Master', rankIndex: 0 },
          { name: 'Grommash Bank', realm: 'Roleplay PvP', level: 12, className: 'Rogue', rankName: 'Member', rankIndex: 2 },
          { name: 'Lyra Crafter', realm: 'Roleplay PvP', level: 60, className: 'Mage', rankName: 'Member', rankIndex: 2 },
          { name: 'Lyra Alt', realm: 'Roleplay PvP', level: 18, className: 'Hunter', rankName: 'Member', rankIndex: 2 },
        ],
      },
      characters: [],
      banks: [
        {
          name: 'Grommash Bank',
          realm: 'Roleplay PvP',
          guildName: 'E2E Test Guild',
          complete: true,
          viewOnly: false,
          observedAt: nowSec,
          items: [
            { itemId: 4338, suffixId: 0, enchantId: 0, name: 'Mageweave Cloth', count: 20, quality: 1, vendorPrice: 250 },
          ],
        },
      ],
      bankLog: [
        { type: 'deposit', bankName: 'Grommash Bank', from: 'Lyra Crafter', itemId: 4338, itemName: 'Mageweave Cloth', quantity: 4, vendorPrice: 250, ts: nowSec - 120 },
        { type: 'money-withdraw', bankName: 'Grommash Bank', to: 'Lyra Crafter', moneyCopper: 500000, ts: nowSec - 60 },
      ],
    });

    // Award helping honor to Lyra Crafter via thank-you note (Lv 60 author -> 6 honor pts)
    const thankRes = await gmPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'add-commendation', characterId: 'bnet:us:1:9201', message: 'Helped new players through Deadmines!' }),
    });
    expect(thankRes.status()).toBe(200);

    // Member checks /roster: sees honor badge, NO Contribution column, NO debt/gold numbers or 0g badges
    await memberPage.goto(`${BASE_URL}/roster`);
    await expect(memberPage.locator('#roster-table .roster-table-header')).not.toContainText('Contribution');

    const lyraRow = memberPage.locator('#roster-table details.roster-row[data-s-name="Lyra Crafter"]');
    await expect(lyraRow).toBeVisible();
    await expect(lyraRow.locator('.profile-stats-badge')).toContainText('[6]');
    await expect(lyraRow.locator('.profile-stats-badge')).not.toContainText('g');
    await lyraRow.locator('summary').click();
    await expect(lyraRow.locator('.roster-details')).not.toContainText('Bank contribution');
    await expect(lyraRow.locator('.roster-details')).not.toContainText('Bank withdrawn');
    await expect(lyraRow.locator('.roster-details')).not.toContainText('Net contribution');

    // Lyra Alt inherits account-wide honor badge ([6]) without any gold/debt text
    const lyraAltRow = memberPage.locator('#roster-table details.roster-row[data-s-name="Lyra Alt"]');
    await expect(lyraAltRow.locator('.profile-stats-badge')).toContainText('[6]');
    await expect(lyraAltRow).toContainText('Alt of Lyra Crafter');

    // Member with zero honor (Grommash Leader) renders NO [0 · 0g] badge at all
    const gmRow = memberPage.locator('#roster-table details.roster-row[data-s-name="Grommash Leader"]');
    await expect(gmRow.locator('.profile-stats-badge')).toHaveCount(0);

    // Member checks Lyra Crafter's profile: no bank contribution/withdrawn/net rows
    await memberPage.goto(`${BASE_URL}/character/bnet%3Aus%3A1%3A9201`);
    await expect(memberPage.locator('#character-summary')).toContainText('Community honor');
    await expect(memberPage.locator('#character-summary')).not.toContainText('Bank contribution');
    await expect(memberPage.locator('#character-summary')).not.toContainText('Bank withdrawn');
    await expect(memberPage.locator('#character-summary')).not.toContainText('Net contribution');

    // Officer (GM) still has full ledger visibility on profile AND on /bank?tab=ledger
    await gmPage.goto(`${BASE_URL}/character/bnet%3Aus%3A1%3A9201`);
    await expect(gmPage.locator('#character-summary')).toContainText('Bank withdrawn');
    await expect(gmPage.locator('#character-summary')).toContainText('Net contribution');
    await expect(gmPage.locator('#character-summary')).toContainText('-49g');

    await gmPage.goto(`${BASE_URL}/bank?tab=ledger`);
    await expect(gmPage.locator('#bank-ledger')).toContainText('Lyra Crafter');
    await expect(gmPage.locator('#bank-ledger')).toContainText('-49g');
  });

  test('2. Partial graduation: main leaves for endgame guild while alt stays — primary link, Kit export, and feedback all persist', async ({ browser }) => {
    await clearMailpit();

    // Move Lyra Crafter (Lv 60 main) to Endgame Raid Guild while Lyra Alt stays in E2E Test Guild
    mockBnet.setCharacterGuild(9201, { id: 9988, name: 'Endgame Raid Guild', slug: 'endgame-raid-guild', rank: 1 });
    mockBnet.setPersona('member');

    // Member refreshes Battle.net characters from /account
    await memberPage.goto(`${BASE_URL}/account`);
    await Promise.all([
      memberPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
      memberPage.locator('a[href="/auth/battlenet"]').click(),
    ]);

    // GM uploads a new Scout roster snapshot reflecting that only Lyra Alt remains in the guild
    const nowSec = Math.floor(Date.now() / 1000) + 10;
    await uploadMockScoutSnapshot(gmPage, {
      schemaVersion: 1,
      snapshotId: `e2e-alumni-2-${randomUUID()}`,
      capturedAt: nowSec,
      source: {
        addonVersion: '0.1.0',
        character: { name: 'Grommash Leader', realm: 'Roleplay PvP' },
        guild: { name: 'E2E Test Guild', realm: 'Roleplay PvP', region: 'us' },
      },
      roster: {
        complete: true,
        members: [
          { name: 'Grommash Leader', realm: 'Roleplay PvP', level: 60, className: 'Warrior', rankName: 'Guild Master', rankIndex: 0 },
          { name: 'Grommash Bank', realm: 'Roleplay PvP', level: 12, className: 'Rogue', rankName: 'Member', rankIndex: 2 },
          { name: 'Lyra Alt', realm: 'Roleplay PvP', level: 18, className: 'Hunter', rankName: 'Member', rankIndex: 2 },
        ],
      },
      characters: [],
      banks: [],
    });

    // Verify Postgres preserved primary_character_id on Lyra Crafter and kept membership_status = 'guild'
    const memRow = (await getPool().query(
      `SELECT active, membership_status, primary_character_id FROM memberships WHERE account_id='bnet:900102' AND guild_id='bnet:us:e2e-test-guild'`
    )).rows[0];
    expect(memRow.active).toBe(true);
    expect(memRow.membership_status).toBe('guild');
    expect(memRow.primary_character_id).toBe('bnet:us:1:9201');

    // Roster displays Lyra Crafter as Graduate with Endgame Raid Guild details & status=alumni filter
    await memberPage.goto(`${BASE_URL}/roster?status=alumni`);
    const gradRow = memberPage.locator('#roster-table details.roster-row[data-s-name="Lyra Crafter"]');
    await expect(gradRow).toBeVisible();
    await expect(gradRow).toContainText('Graduate');
    await gradRow.locator('summary').click();
    await expect(gradRow.locator('.roster-details')).toContainText('Endgame Raid Guild');
    await expect(memberPage.locator('#roster-table details.roster-row[data-s-name="Lyra Alt"]')).toHaveCount(0);

    // Lyra Alt's profile still points to graduated primary Lyra Crafter and inherits rolled-up honor
    await memberPage.goto(`${BASE_URL}/character/bnet%3Aus%3A1%3A9202`);
    await expect(memberPage.locator('#character-summary')).toContainText('Primary character');
    await expect(memberPage.locator('#character-summary a.profile-link', { hasText: 'Lyra Crafter' })).toBeVisible();
    await expect(memberPage.locator('#character-summary')).toContainText('Graduate');
    await expect(memberPage.locator('h1 .profile-stats-badge')).toContainText('[6]');

    // Kit export (/api/guild-addon-data) exports both Graduate main and in-guild alt with clean tier standing, rolled-up rep, and zero gold/debt fields
    const addonRes = await gmPage.request.get(`${BASE_URL}/api/guild-addon-data`);
    expect(addonRes.status()).toBe(200);
    const addonData = await addonRes.json();
    const kitMain = addonData.members.find(m => m.name === 'Lyra Crafter');
    const kitAlt = addonData.members.find(m => m.name === 'Lyra Alt');
    expect(kitMain).toBeTruthy();
    expect(kitMain.rank).toBe('Graduate');
    expect(kitMain.standing).toBe('Friendly');
    expect(kitMain.rep).toBe(6);
    expect(kitMain.net).toBe('');
    expect(kitMain.netNeg).toBe(false);
    expect(kitMain.donated).toBe('');
    expect(kitAlt).toBeTruthy();
    expect(kitAlt.main).toBe('Lyra Crafter');
    expect(kitAlt.standing).toBe('Friendly');
    expect(kitAlt.rep).toBe(6);
    expect(kitAlt.net).toBe('');
    expect(kitAlt.netNeg).toBe(false);

    // Partial graduation: bank request character selector only offers active in-guild alt (never graduated main)
    await memberPage.goto(`${BASE_URL}/bank`);
    const requestCharOptions = await memberPage.locator('#bank-request-character option').allTextContents();
    expect(requestCharOptions).toEqual(['Lyra Alt']);

    // Account-wide 24h commendation cooldown still enforces across graduated main + in-guild alt
    const dupAltThankRes = await gmPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'add-commendation', characterId: 'bnet:us:1:9202', message: 'Trying to double-thank alt within 24h' }),
    });
    expect(dupAltThankRes.status()).toBe(429);

    // Officer bank ledger retains graduated Lyra Crafter's -49g withdrawal/net balance for abuse checks
    await gmPage.goto(`${BASE_URL}/bank?tab=ledger`);
    await expect(gmPage.locator('#bank-ledger')).toContainText('Lyra Crafter');
    await expect(gmPage.locator('#bank-ledger')).toContainText('-49g');

    // Guild chat recap (/api/recap) omits Top Donors gold leaderboard
    const recapRes = await gmPage.request.get(`${BASE_URL}/api/recap`);
    expect(recapRes.status()).toBe(200);
    const recapJson = await recapRes.json();
    const allRecapLines = [
      ...(recapJson.composer?.recap?.['7'] || []),
      ...(recapJson.composer?.leaderboard || []),
      ...(recapJson.composer?.leaderboardRepOnly || []),
    ].join('\n');
    expect(allRecapLines).not.toContain('Top Donors');
    expect(allRecapLines).not.toContain('Top donors');
    expect(allRecapLines).toContain('Lyra Crafter');

    // Public feedback page still lets an outsider thank graduated Lyra Crafter -> increments account-wide honor + Mailpit email
    const outsiderCtx = await browser.newContext();
    try {
      const outsiderPage = await signInAs(outsiderCtx, 'outsider', { startUrl: `${BASE_URL}/e2e-test-guild/feedback?for=9201` });
      await expect(outsiderPage.locator('[data-picker-chips] .member-chip', { hasText: 'Lyra Crafter' })).toBeVisible();
      await outsiderPage.locator('textarea[name="message"]').fill('Came back to help us clear Scarlet Monastery even after graduating!');
      await Promise.all([
        outsiderPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
        outsiderPage.locator('button[type="submit"]:has-text("Send thank-you note")').click(),
      ]);

      const thanksMail = await waitForEmail({ to: 'member@e2e.local', subjectIncludes: 'Wandering Stranger thanked Lyra Crafter' });
      expect(thanksMail.Text).toContain('Scarlet Monastery');
    } finally {
      await outsiderCtx.close();
    }

    // Both Lyra Crafter and Lyra Alt now reflect 9 account-wide honor (6 + 3 from Lv 30 outsider)
    await memberPage.goto(`${BASE_URL}/character/bnet%3Aus%3A1%3A9202`);
    await expect(memberPage.locator('h1 .profile-stats-badge')).toContainText('[9]');
  });

  test('3. Full graduation: no alts remain in guild — account transitions to Graduate (alumni) with read/thank access and guild-only actions blocked', async () => {
    // Move Lyra Alt out of E2E Test Guild as well
    mockBnet.setCharacterGuild(9202, { id: 9988, name: 'Endgame Raid Guild', slug: 'endgame-raid-guild', rank: 2 });
    mockBnet.setPersona('member');

    // Member refreshes Battle.net characters with zero characters remaining in E2E Test Guild
    await memberPage.goto(`${BASE_URL}/account`);
    await Promise.all([
      memberPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
      memberPage.locator('a[href="/auth/battlenet"]').click(),
    ]);

    // GM uploads updated Scout roster without Lyra Alt
    const nowSec = Math.floor(Date.now() / 1000) + 20;
    await uploadMockScoutSnapshot(gmPage, {
      schemaVersion: 1,
      snapshotId: `e2e-alumni-3-${randomUUID()}`,
      capturedAt: nowSec,
      source: {
        addonVersion: '0.1.0',
        character: { name: 'Grommash Leader', realm: 'Roleplay PvP' },
        guild: { name: 'E2E Test Guild', realm: 'Roleplay PvP', region: 'us' },
      },
      roster: {
        complete: true,
        members: [
          { name: 'Grommash Leader', realm: 'Roleplay PvP', level: 60, className: 'Warrior', rankName: 'Guild Master', rankIndex: 0 },
          { name: 'Grommash Bank', realm: 'Roleplay PvP', level: 12, className: 'Rogue', rankName: 'Member', rankIndex: 2 },
        ],
      },
      characters: [],
      banks: [],
    });

    // Verify Postgres membership transitioned to active alumni with preserved primary_character_id
    const memRow = (await getPool().query(
      `SELECT active, role, membership_status, graduated_at, primary_character_id FROM memberships WHERE account_id='bnet:900102' AND guild_id='bnet:us:e2e-test-guild'`
    )).rows[0];
    expect(memRow.active).toBe(true);
    expect(memRow.role).toBe('member');
    expect(memRow.membership_status).toBe('alumni');
    expect(memRow.graduated_at).toBeTruthy();
    expect(memRow.primary_character_id).toBe('bnet:us:1:9201');

    // Graduate sees Graduate badge on /account, can save profile plug, and sees Kit download notice
    await memberPage.goto(`${BASE_URL}/account`);
    await expect(memberPage.locator('.account-strip')).toContainText('Graduate');
    await expect(memberPage.locator('#addon-sync')).toContainText('Download guild addon');
    await expect(memberPage.locator('#addon-sync')).not.toContainText('Download sync addon');

    await memberPage.locator('#profile-plug input[name="plug"]').fill('Happy to tank dungeons for guildies anytime!');
    await Promise.all([
      memberPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
      memberPage.locator('#profile-plug button[type="submit"]').click(),
    ]);

    // Graduate keeps access to /roster, /professions, /activity, and /bank (read-only notice, no Request item button)
    await memberPage.goto(`${BASE_URL}/roster`);
    await expect(memberPage.locator('#roster-table')).toContainText('Lyra Crafter');
    await expect(memberPage.locator('#roster-table')).toContainText('Grommash Leader');

    await memberPage.goto(`${BASE_URL}/bank`);
    await expect(memberPage.getByText(/viewing the guild bank as a Graduate/i)).toBeVisible();
    await expect(memberPage.locator('a.explorer-tab', { hasText: 'Contribution ledger' })).toHaveCount(0);
    await expect(memberPage.locator('.fav-heart')).toHaveCount(0);
    await memberPage.locator('summary:has-text("Mageweave Cloth")').click();
    await expect(memberPage.locator('details[open] button[data-open-request-modal]')).toHaveCount(0);

    // Officer ledger still retains full graduate's -49g balance on /bank?tab=ledger and hides 404 mutation forms on graduate profile
    await gmPage.goto(`${BASE_URL}/bank?tab=ledger`);
    await expect(gmPage.locator('#bank-ledger')).toContainText('Lyra Crafter');
    await expect(gmPage.locator('#bank-ledger')).toContainText('-49g');
    await gmPage.goto(`${BASE_URL}/character/bnet%3Aus%3A1%3A9201`);
    await expect(gmPage.locator('#character-summary')).toContainText('-49g');
    await expect(gmPage.locator('#character-titles')).toHaveCount(0);
    await expect(gmPage.locator('#character-contribution')).toHaveCount(0);

    // Graduate CAN still thank a guildmate and create a review link in the community guild (even while in Endgame Raid Guild)
    const commendRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'add-commendation', characterId: 'bnet:us:1:9101', message: 'Thanks for keeping the community welcoming!' }),
    });
    expect(commendRes.status()).toBe(200);

    const shortenRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'shorten-review-link', characterId: 'bnet:us:1:9201' }),
    });
    expect(shortenRes.status()).toBe(200);

    // Graduate is BLOCKED (403) on guild-only mutations: bank request, sync token, favorite, set-offer, and /api/sync
    const bankReqRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'request-item', itemKey: '4338:0:0', quantity: 1, characterId: 'bnet:us:1:9201', note: 'Should be blocked' }),
    });
    expect(bankReqRes.status()).toBe(403);

    const tokenRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'issue-token', scope: 'member' }),
    });
    expect(tokenRes.status()).toBe(403);

    const favRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'favorite', itemKey: '4338:0:0' }),
    });
    expect(favRes.status()).toBe(403);

    const offerRes = await memberPage.request.post(`${BASE_URL}/api/actions`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({ action: 'set-offer', recipeKey: 'bnet:us:1:9201:197:12078', offered: true }),
    });
    expect(offerRes.status()).toBe(403);

    const syncRes = await memberPage.request.post(`${BASE_URL}/api/sync`, {
      headers: { Origin: BASE_URL, 'Content-Type': 'application/json' },
      data: JSON.stringify({
        schemaVersion: 1,
        snapshotId: `alumni-blocked-${randomUUID()}`,
        capturedAt: nowSec + 5,
        source: { addonVersion: '0.1.0', character: { name: 'Lyra Crafter', realm: 'Roleplay PvP' }, guild: { name: 'E2E Test Guild', realm: 'Roleplay PvP', region: 'us' } },
        characters: [],
        banks: [],
      }),
    });
    expect(syncRes.status()).toBe(403);

    // Rejoining: moving Lyra Alt back into E2E Test Guild upgrades membership_status back to 'guild' and clears graduated_at
    mockBnet.setCharacterGuild(9202, { id: 9901, name: 'E2E Test Guild', slug: 'e2e-test-guild', rank: 2 });
    mockBnet.setPersona('member');
    await memberPage.goto(`${BASE_URL}/account`);
    await Promise.all([
      memberPage.waitForNavigation({ waitUntil: 'domcontentloaded' }),
      memberPage.locator('a[href="/auth/battlenet"]').click(),
    ]);
    const rejoinedRow = (await getPool().query(
      `SELECT active, membership_status, graduated_at FROM memberships WHERE account_id='bnet:900102' AND guild_id='bnet:us:e2e-test-guild'`
    )).rows[0];
    expect(rejoinedRow.active).toBe(true);
    expect(rejoinedRow.membership_status).toBe('guild');
    expect(rejoinedRow.graduated_at).toBeNull();
  });
});
