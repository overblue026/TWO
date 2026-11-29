const timeline = require(__hooks + "/timeline.js");
const retention = require(__hooks + "/retention.js");

function filter(space, type = "all", term = "") {
  if (!["all", "text", "voice", "attachment"].includes(type) || typeof term !== "string" || term.length > 80) {
    throw new BadRequestError("Invalid chat filter");
  }
  let expression = "space = {:space} && kind != 'reaction'";
  if (type === "text") expression += " && (kind = 'text' || kind = 'quick')";
  if (type === "voice") expression += " && kind = 'voice'";
  if (type === "attachment") expression += " && kind = 'attachment' && attachment != '' && recalled = false && attachment_expired = false && created > {:cutoff}";
  if (term.trim()) expression += " && body ~ {:term}";
  return {expression, params: {space, term: term.trim(), cutoff: retention.cutoff()}};
}

function stats(app, space) {
  const result = new DynamicModel({activeAttachmentBytes: 0, activeAttachmentCount: 0, unknownAttachmentCount: 0});
  app.db().newQuery("SELECT COALESCE(SUM(CASE WHEN attachment_size >= 0 THEN attachment_size ELSE 0 END), 0) AS activeAttachmentBytes," +
    " COALESCE(SUM(CASE WHEN attachment_size < 0 THEN 1 ELSE 0 END), 0) AS unknownAttachmentCount," +
    " COUNT(*) AS activeAttachmentCount FROM messages WHERE space = {:space} AND attachment != ''" +
    " AND attachment_expired = false AND recalled = false AND created > {:cutoff}")
    .bind({space, cutoff: retention.cutoff()}).one(result);
  return {...result, retentionDays: retention.days};
}

function clear(e) {
  timeline.admin(e);
  const input = e.requestInfo().body;
  if (input.confirmation !== "清空聊天" || !Number.isSafeInteger(input.epoch) || input.epoch < 0) {
    throw new BadRequestError("请再次确认清空当前空间聊天");
  }
  let result;
  e.app.runInTransaction(app => {
    const space = timeline.active(e, app);
    if (input.space !== space.id) throw new NotFoundError("Space unavailable");
    if (input.epoch !== space.getInt("chat_epoch")) throw new ApiError(409, "Chat was reset; refresh and confirm again");
    const params = {space: space.id};
    const erase = (collection, expression, values = params) => {
      while (true) {
        const rows = app.findRecordsByFilter(collection, expression, "", 100, 0, values);
        if (!rows.length) break;
        for (const row of rows) app.delete(row);
      }
    };
    erase("message_reactions", "message.space = {:space}");
    erase("notification_mail", "message.space = {:space}");
    erase("chat_reads", "space = {:space}");
    erase("ai_turns", "thread.space = {:space}");
    erase("ai_threads", "space = {:space}");
    erase("messages", "space = {:space}");
    retention.removeExports(app, space.id);
    const config = app.findRecordById("two_config", "twoappsettings1");
    const automatic = JSON.parse(config.getString("automatic_actions") || "null");
    if (automatic?.space === space.id) config.set("automatic_actions", null);
    config.set("revision", config.getInt("revision") + 1);
    app.save(config);
    space.set("chat_epoch", space.getInt("chat_epoch") + 1);
    space.set("unread_since", new Date().toISOString());
    timeline.tick(app, space);
    result = {space: space.id, epoch: space.getInt("chat_epoch"), revision: space.getInt("chat_revision")};
  });
  return e.json(200, result);
}

function exportMessages(e) {
  timeline.admin(e);
  const space = timeline.active(e);
  const input = e.requestInfo().body;
  if (input.space !== space.id) throw new NotFoundError("Space unavailable");
  const selection = filter(space.id, input.type, input.q);
  const epoch = space.getInt("chat_epoch");
  const revision = space.getInt("chat_revision");
  let expires = Date.now() + 3600000;
  const folder = $os.tempDir() + "/two-chat-export-" + $security.randomString(24);
  $os.mkdir(folder, 448);
  let root;
  let fsys;
  let manifest;
  try {
    root = $os.openRoot(folder);
    root.mkdirAll("files", 448);
    manifest = root.create("messages.jsonl");
    fsys = e.app.newFilesystem();
    let after = "";
    while (true) {
      const rows = e.app.findRecordsByFilter("messages", selection.expression + " && id > {:after}", "id", 100, 0, {...selection.params, after});
      if (!rows.length) break;
      for (const row of rows) {
        const data = row.publicExport();
        const hasFile = !!row.getString("attachment") && !retention.expired(row) && !row.getBool("recalled") && !row.getBool("hidden");
        data.attachment_expired = retention.expired(row);
        if (!hasFile) data.attachment = "";
        if (hasFile) {
          const relative = "files/" + row.id + "/" + row.getString("attachment");
          root.mkdirAll("files/" + row.id, 448);
          let source;
          let destination;
          try {
            source = fsys.getReader(row.baseFilesPath() + "/" + row.getString("attachment"));
            destination = root.create(relative);
            source.writeTo(destination);
          } finally {
            destination?.close();
            source?.close();
          }
          data.export_file = relative;
          expires = Math.min(expires, Date.parse(row.getString("created").replace(" ", "T")) + retention.lifetime);
        }
        manifest.writeString(JSON.stringify(data) + "\n");
      }
      after = rows[rows.length - 1].id;
    }
    manifest.close();
    manifest = null;
    $os.cmd("python3", __hooks + "/export_zip.py", folder).run();
    let saved;
    e.app.runInTransaction(app => {
      const current = timeline.active(e, app);
      if (current.id !== space.id || current.getInt("chat_epoch") !== epoch || current.getInt("chat_revision") !== revision || expires <= Date.now()) {
        throw new ApiError(409, "聊天已更新，请重新导出");
      }
      const row = new Record(app.findCollectionByNameOrId("chat_exports"));
      row.load({space: space.id, owner: e.auth.id, chat_epoch: epoch, expires_at: new Date(expires).toISOString(),
        attachment_name: "TWO-chat-" + new Date().toISOString().slice(0, 10) + ".zip"});
      row.set("attachment", $filesystem.fileFromPath(folder + "/export.zip"));
      app.save(row);
      saved = row.publicExport();
    });
    return e.json(201, saved);
  } finally {
    manifest?.close();
    fsys?.close();
    root?.close();
    $os.removeAll(folder);
  }
}

module.exports = {filter, stats, clear, exportMessages};
