cronAdd("two-attachment-retention", "*/10 * * * *", () => require(__hooks + "/retention.js").prune($app));

onFileDownloadRequest(e => {
  if (require(__hooks + "/retention.js").expired(e.record)) throw new NotFoundError("附件已过期");
  return e.next();
}, "messages");

onFileDownloadRequest(e => {
  const space = e.app.findRecordById("spaces", e.record.getString("space"));
  if (Date.parse(e.record.getString("expires_at").replace(" ", "T")) <= Date.now() ||
      space.getInt("chat_epoch") !== e.record.getInt("chat_epoch")) {
    throw new NotFoundError("导出已过期");
  }
  return e.next();
}, "chat_exports");
