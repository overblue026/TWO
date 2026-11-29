const days = 7;
const lifetime = days * 86400000;

function expired(row, now = Date.now()) {
  return row.getBool("attachment_expired") ||
    (!!row.getString("attachment") && Date.parse(row.getString("created").replace(" ", "T")) + lifetime <= now);
}

function cutoff() {
  return new Date(Date.now() - lifetime).toISOString().replace("T", " ");
}

function removeExports(app, space) {
  for (const row of app.findRecordsByFilter("chat_exports", "space = {:space}", "", 0, 0, {space})) app.delete(row);
}

function prune(app) {
  let count = 0;
  while (true) {
    const rows = app.findRecordsByFilter("messages", "attachment != '' && created <= {:cutoff}", "", 100, 0, {cutoff: cutoff()});
    if (!rows.length) break;
    app.runInTransaction(tx => {
      const spaces = new Map();
      for (const old of rows) {
        const row = tx.findRecordById("messages", old.id);
        if (!expired(row)) continue;
        const spaceId = row.getString("space");
        const space = spaces.get(spaceId) || tx.findRecordById("spaces", spaceId);
        spaces.set(spaceId, space);
        row.load({attachment: "", attachment_expired: true, attachment_size: 0});
        require(__hooks + "/timeline.js").tick(tx, space, row);
        count++;
      }
    });
  }
  for (const row of app.findRecordsByFilter("chat_exports", "expires_at <= @now", "", 0, 0)) app.delete(row);
  return count;
}

module.exports = {days, lifetime, cutoff, expired, removeExports, prune};
