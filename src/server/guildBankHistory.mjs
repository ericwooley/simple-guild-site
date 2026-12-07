function sameHistoryEntry(prevObs, prev, nextObs, next) {
  if (!prev || !next) return false;
  if (prev.type !== next.type) return false;
  if (String(prev.actor || '').trim().toLowerCase() !== String(next.actor || '').trim().toLowerCase()) return false;
  if ((Number(prev.itemId) || 0) !== (Number(next.itemId) || 0)) return false;
  if ((Number(prev.count) || 0) !== (Number(next.count) || 0)) return false;
  if ((Number(prev.moneyCopper) || 0) !== (Number(next.moneyCopper) || 0)) return false;
  // WoW reports age in whole hours; true timestamp lies within [obs - age - 3600, obs - age + 3600].
  const prevEst = Number(prevObs) - Number(prev.ageSeconds || 0);
  const nextEst = Number(nextObs) - Number(next.ageSeconds || 0);
  return Math.abs(prevEst - nextEst) <= 7200;
}

export function reconcileNewGuildBankEntries(prevObservedAt, prevEntries = [], nextObservedAt, nextEntries = []) {
  if (!Array.isArray(nextEntries) || !nextEntries.length) return [];
  if (!Array.isArray(prevEntries) || !prevEntries.length || !prevObservedAt) return nextEntries;

  const maxOverlap = Math.min(prevEntries.length, nextEntries.length);
  for (let overlap = maxOverlap; overlap >= 1; overlap -= 1) {
    let matched = true;
    const prevOffset = prevEntries.length - overlap;
    for (let i = 0; i < overlap; i += 1) {
      if (!sameHistoryEntry(prevObservedAt, prevEntries[prevOffset + i], nextObservedAt, nextEntries[i])) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return nextEntries.slice(overlap);
    }
  }
  return nextEntries;
}

export function guildBankHistoryToBankLog(captures = []) {
  if (!Array.isArray(captures) || !captures.length) return [];
  const out = [];
  for (const capture of captures) {
    const tabId = Number(capture?.tabId);
    const observedAt = Number(capture?.observedAt);
    if (!Number.isSafeInteger(tabId) || tabId < 0 || !Number.isSafeInteger(observedAt) || observedAt <= 0) continue;
    const bankName = tabId === 0 ? 'Guild Bank' : `Guild bank tab ${tabId}`;
    for (const entry of capture.entries ?? []) {
      const type = entry?.type;
      if (type !== 'deposit' && type !== 'withdraw' && type !== 'money-deposit' && type !== 'money-withdraw') continue;
      const actor = typeof entry.actor === 'string' ? entry.actor.trim() : '';
      const ageSeconds = Number(entry.ageSeconds);
      if (!actor || !Number.isFinite(ageSeconds) || ageSeconds < 0) continue;
      const rawTs = observedAt - Math.floor(ageSeconds);
      if (rawTs <= 0) continue;
      if (type === 'money-deposit' || type === 'money-withdraw') {
        const moneyCopper = Number(entry.moneyCopper);
        if (!Number.isSafeInteger(moneyCopper) || moneyCopper <= 0) continue;
        out.push({
          type,
          bankName,
          ts: rawTs,
          from: type === 'money-deposit' ? actor : null,
          to: type === 'money-withdraw' ? actor : null,
          moneyCopper,
          note: 'Guild Bank',
        });
        continue;
      }
      const itemId = Number.isSafeInteger(entry.itemId) && entry.itemId > 0 ? entry.itemId : null;
      const count = Number.isSafeInteger(entry.count) && entry.count > 0 ? entry.count : 1;
      const itemName = typeof entry.itemName === 'string' && entry.itemName.trim() ? entry.itemName.trim() : (itemId ? `Item #${itemId}` : null);
      out.push({
        type,
        bankName,
        ts: rawTs,
        from: type === 'deposit' ? actor : null,
        to: type === 'withdraw' ? actor : null,
        itemId,
        suffixId: 0,
        item: itemName,
        count,
        note: 'Guild Bank',
      });
    }
  }
  return out;
}

export async function saveGuildBankHistory(db, guildId, captures = []) {
  const newCaptures = [];
  for (const capture of captures) {
    const prevCap = (await db.query(
      `SELECT observed_at AS "observedAt" FROM guild_bank_history_captures WHERE guild_id=$1 AND tab_id=$2`,
      [guildId, capture.tabId]
    )).rows[0];
    const prevEntries = prevCap
      ? (await db.query(
          `SELECT type, actor, item_id AS "itemId", item_name AS "itemName", count, money_copper AS "moneyCopper", age_seconds AS "ageSeconds"
           FROM guild_bank_history_entries
           WHERE guild_id=$1 AND tab_id=$2
           ORDER BY position ASC`,
          [guildId, capture.tabId]
        )).rows
      : [];

    const updated = await db.query(
      `INSERT INTO guild_bank_history_captures(guild_id,tab_id,observed_at) VALUES($1,$2,$3)
       ON CONFLICT(guild_id,tab_id) DO UPDATE SET observed_at=excluded.observed_at
       WHERE guild_bank_history_captures.observed_at < excluded.observed_at RETURNING tab_id`,
      [guildId, capture.tabId, capture.observedAt]
    );
    if (!updated.rowCount) continue;

    const newEntries = reconcileNewGuildBankEntries(
      prevCap ? Number(prevCap.observedAt) : 0,
      prevEntries,
      capture.observedAt,
      capture.entries
    );
    if (newEntries.length) {
      newCaptures.push({ tabId: capture.tabId, observedAt: capture.observedAt, entries: newEntries });
    }

    await db.query('DELETE FROM guild_bank_history_entries WHERE guild_id=$1 AND tab_id=$2', [guildId, capture.tabId]);
    for (const [position, entry] of capture.entries.entries()) {
      await db.query(
        `INSERT INTO guild_bank_history_entries
         (guild_id,tab_id,position,type,actor,item_id,item_name,count,money_copper,age_seconds,from_tab,to_tab)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)`,
        [guildId, capture.tabId, position, entry.type, entry.actor, entry.itemId ?? null, entry.itemName ?? null,
          entry.count ?? 0, entry.moneyCopper ?? 0, entry.ageSeconds, entry.fromTab ?? null, entry.toTab ?? null]
      );
    }
  }
  return newCaptures;
}

export async function loadGuildBankHistory(db, guildId) {
  return (await db.query(
    `SELECT e.tab_id AS "tabId", e.type, e.actor, e.item_id AS "itemId", e.item_name AS "itemName",
       e.count, e.money_copper AS "moneyCopper", e.from_tab AS "fromTab", e.to_tab AS "toTab",
       to_timestamp(c.observed_at - e.age_seconds) AS "occurredAt",
       to_timestamp(c.observed_at) AS "observedAt"
     FROM guild_bank_history_entries e
     JOIN guild_bank_history_captures c USING(guild_id,tab_id)
     WHERE e.guild_id=$1 ORDER BY "occurredAt" DESC, e.tab_id, e.position DESC`, [guildId]
  )).rows.map(row => ({
    ...row, moneyCopper: Number(row.moneyCopper ?? 0), occurredAt: row.occurredAt.toISOString(), observedAt: row.observedAt.toISOString()
  }));
}
