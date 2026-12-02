export function guildBankHistoryToBankLog(captures = []) {
  if (!Array.isArray(captures) || !captures.length) return [];
  const out = [];
  for (const capture of captures) {
    const tabId = Number(capture?.tabId);
    const observedAt = Number(capture?.observedAt);
    if (!Number.isSafeInteger(tabId) || tabId < 1 || !Number.isSafeInteger(observedAt) || observedAt <= 0) continue;
    const bankName = `Guild bank tab ${tabId}`;
    for (const entry of capture.entries ?? []) {
      const type = entry?.type;
      if (type !== 'deposit' && type !== 'withdraw') continue;
      const actor = typeof entry.actor === 'string' ? entry.actor.trim() : '';
      const ageSeconds = Number(entry.ageSeconds);
      if (!actor || !Number.isFinite(ageSeconds) || ageSeconds < 0) continue;
      const rawTs = observedAt - Math.floor(ageSeconds);
      if (rawTs <= 0) continue;
      // WoW's GetGuildBankTransaction reports age in whole hours; snap to nearest hour so re-syncs deduplicate cleanly.
      const ts = Math.round(rawTs / 3600) * 3600;
      const itemId = Number.isSafeInteger(entry.itemId) && entry.itemId > 0 ? entry.itemId : null;
      const count = Number.isSafeInteger(entry.count) && entry.count > 0 ? entry.count : 1;
      const itemName = typeof entry.itemName === 'string' && entry.itemName.trim() ? entry.itemName.trim() : (itemId ? `Item #${itemId}` : null);
      out.push({
        type,
        bankName,
        ts,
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
  for (const capture of captures) {
    const updated = await db.query(
      `INSERT INTO guild_bank_history_captures(guild_id,tab_id,observed_at) VALUES($1,$2,$3)
       ON CONFLICT(guild_id,tab_id) DO UPDATE SET observed_at=excluded.observed_at
       WHERE guild_bank_history_captures.observed_at < excluded.observed_at RETURNING tab_id`,
      [guildId, capture.tabId, capture.observedAt]
    );
    if (!updated.rowCount) continue;
    await db.query('DELETE FROM guild_bank_history_entries WHERE guild_id=$1 AND tab_id=$2', [guildId, capture.tabId]);
    for (const [position, entry] of capture.entries.entries()) {
      await db.query(
        `INSERT INTO guild_bank_history_entries
         (guild_id,tab_id,position,type,actor,item_id,item_name,count,age_seconds,from_tab,to_tab)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)`,
        [guildId,capture.tabId,position,entry.type,entry.actor,entry.itemId,entry.itemName,
          entry.count,entry.ageSeconds,entry.fromTab ?? null,entry.toTab ?? null]
      );
    }
  }
}

export async function loadGuildBankHistory(db, guildId) {
  return (await db.query(
    `SELECT e.tab_id AS "tabId", e.type, e.actor, e.item_id AS "itemId", e.item_name AS "itemName",
       e.count, e.from_tab AS "fromTab", e.to_tab AS "toTab",
       to_timestamp(c.observed_at - e.age_seconds) AS "occurredAt",
       to_timestamp(c.observed_at) AS "observedAt"
     FROM guild_bank_history_entries e
     JOIN guild_bank_history_captures c USING(guild_id,tab_id)
     WHERE e.guild_id=$1 ORDER BY "occurredAt" DESC, e.tab_id, e.position DESC`, [guildId]
  )).rows.map(row => ({
    ...row, occurredAt: row.occurredAt.toISOString(), observedAt: row.observedAt.toISOString()
  }));
}
