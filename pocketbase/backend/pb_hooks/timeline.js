const id = /^[a-z0-9]{15}$/;
const emojiCatalog = require(__hooks + "/emoji_catalog.js");
const retention = require(__hooks + "/retention.js");
const visible = "space = {:space} && kind != 'reaction' && hidden = false";

function one(app, collection, filter, params) {
  return app.findRecordsByFilter(collection, filter, "", 1, 0, params)[0];
}

function active(e, app = e.app) {
  const user = app.findRecordById("users", e.auth.id);
  return require(__hooks + "/two.js").currentSpace(app, user.id, user.getString("space"));
}

function admin(e) {
  if (e.auth.id !== $os.getenv("TWO_ADMIN_USER_ID")) throw new ForbiddenError("Administrator required");
}

function tick(app, space, message) {
  const revision = space.getInt("chat_revision") + 1;
  space.set("chat_revision", revision);
  if (message) {
    message.set("revision", revision);
    app.save(message);
  }
  app.save(space);
}

function cursor(message) {
  return message.getString("created") + "|" + message.id;
}

function target(app, space, messageId) {
  if (typeof messageId !== "string" || !id.test(messageId)) throw new BadRequestError("Invalid message");
  const message = app.findRecordById("messages", messageId);
  if (message.getString("space") !== space.id || message.getString("kind") === "reaction") {
    throw new NotFoundError("Message unavailable");
  }
  return message;
}

function setReaction(app, message, owner, emoji) {
  const params = { message: message.id, owner };
  const prior = one(app, "message_reactions", "message = {:message} && owner = {:owner}", params);
  if (!emoji) {
    if (prior) app.delete(prior);
    return;
  }
  const reaction = prior || new Record(app.findCollectionByNameOrId("message_reactions"));
  reaction.load({ ...params, emoji });
  app.save(reaction);
}

function selectIds(app, collection, field, ids) {
  if (!ids.length) return [];
  const params = {};
  const condition = ids.map((item, i) => {
    params["id" + i] = item;
    return field + " = {:id" + i + "}";
  }).join(" || ");
  return app.findRecordsByFilter(collection, condition, "", 0, 0, params);
}

function cards(app, space, records) {
  const allowed = records.filter(row => !row.getBool("hidden") && !row.getBool("recalled"));
  const reactions = {};
  for (const row of selectIds(app, "message_reactions", "message", allowed.map(row => row.id))) {
    const key = row.getString("message");
    (reactions[key] ||= []).push({ owner: row.getString("owner"), emoji: row.getString("emoji") });
  }
  const quotes = {};
  const ids = [...new Set(allowed.map(row => row.getString("reply_to")).filter(Boolean))];
  for (const row of selectIds(app, "messages", "id", ids)) {
    if (row.getString("space") === space.id && !row.getBool("hidden") && !row.getBool("recalled")) {
      quotes[row.id] = row.getString("body");
    }
  }
  return records.map(row => {
    if (row.getBool("hidden")) return { id: row.id, hidden: true };
    const data = row.publicExport();
    data.attachment_expired = retention.expired(row);
    if (row.getBool("recalled")) {
      delete data.voice_duration_ms;
      delete data.voice_waveform;
    }
    return {
      ...data, attachment: row.getBool("recalled") || data.attachment_expired ? "" : data.attachment,
      attachment_name: row.getBool("recalled") ? "" : data.attachment_name,
      cursor: cursor(row), reactions: reactions[row.id] || [],
      quoted_body: row.getBool("recalled") ? "" : quotes[row.getString("reply_to")] || "",
    };
  });
}

function chat(e) {
  const space = active(e);
  const app = e.app;
  const query = e.request.url.query();
  const expected = query.get("space");
  if (expected && expected !== space.id) throw new NotFoundError("Space unavailable");
  const epoch = space.getInt("chat_epoch");
  const requestedEpoch = query.get("epoch");
  if (requestedEpoch !== "" && (!/^\d+$/.test(requestedEpoch) || !Number.isSafeInteger(Number(requestedEpoch)))) {
    throw new BadRequestError("Invalid chat epoch");
  }
  const reset = requestedEpoch !== "" && Number(requestedEpoch) !== epoch;
  const before = reset ? "" : query.get("before");
  const since = reset ? "" : query.get("since");
  const params = { space: space.id };
  let records;
  let more;
  let revision = space.getInt("chat_revision");
  if (since !== "") {
    params.since = Number(since);
    if (!Number.isSafeInteger(params.since) || params.since < 0) throw new BadRequestError("Invalid revision");
    records = app.findRecordsByFilter("messages",
      "space = {:space} && kind != 'reaction' && revision > {:since}",
      "revision", 81, 0, params);
    more = records.length > 80;
    records = records.slice(0, 80);
    if (records.length) revision = Math.max(revision, records[records.length - 1].getInt("revision"));
    if (more) revision = records[records.length - 1].getInt("revision");
  } else {
    let filter = visible;
    if (before) {
      const [created, messageId] = before.split("|");
      if (!created || !id.test(messageId || "") || before.length > 48) throw new BadRequestError("Invalid cursor");
      params.created = created;
      params.id = messageId;
      filter += " && (created < {:created} || (created = {:created} && id < {:id}))";
    }
    records = app.findRecordsByFilter("messages", filter, "-created,-id", 41, 0, params);
    more = records.length > 40;
    records = records.slice(0, 40);
  }
  const mine = one(app, "chat_reads", "space = {:space} && reader = {:reader}", { space: space.id, reader: e.auth.id });
  const partner = one(app, "chat_reads", "space = {:space} && reader != {:reader}", { space: space.id, reader: e.auth.id });
  const after = mine?.getString("cursor") || "";
  const [lastAt, lastId = ""] = after.split("|");
  const unreadParams = { space: space.id, me: e.auth.id, lastAt, lastId, baseline: space.getString("unread_since") };
  const unreadFilter = visible + " && recalled = false && sender != {:me} && created > {:baseline}" +
    " && (created > {:lastAt} || (created = {:lastAt} && id > {:lastId}))";
  const latest = app.findRecordsByFilter("messages", unreadFilter, "-created,-id", 1, 0, unreadParams)[0];
  return e.json(200, {
    space: space.id, items: cards(app, space, records), more, revision, epoch, reset,
    read: after, partnerRead: partner?.getString("cursor") || "",
    unread: app.countRecords("messages", $dbx.exp(unreadFilter.replaceAll("&&", "AND"), unreadParams)),
    preview: latest?.getString("body") || "",
    statuses: app.findRecordsByFilter("statuses", "space = {:space}", "-updated", 2, 0, { space: space.id }).map(row => row.publicExport()),
    features: require(__hooks + "/two_ai.js").featureValues(app, e.auth.id, space.id),
  });
}

function change(e) {
  const action = e.request.pathValue("operation");
  const data = e.requestInfo().body;
  if (action === "hide") admin(e);
  e.app.runInTransaction((app) => {
    const space = active(e, app);
    if (data.space !== space.id) throw new NotFoundError("Space unavailable");
    const message = target(app, space, data.message);
    if (action === "read") {
      if (message.getBool("hidden") || message.getBool("recalled") || message.getString("sender") === e.auth.id) {
        throw new BadRequestError("Message is not readable");
      }
      const fields = { space: space.id, reader: e.auth.id };
      const prior = one(app, "chat_reads", "space = {:space} && reader = {:reader}", fields);
      if (prior && prior.getString("cursor") >= cursor(message)) return;
      const row = prior || new Record(app.findCollectionByNameOrId("chat_reads"));
      row.load({ ...fields, cursor: cursor(message) });
      app.save(row);
      tick(app, space);
    } else if (action === "react") {
      if (message.getBool("hidden") || message.getBool("recalled")) throw new NotFoundError("Message unavailable");
      if (data.emoji !== "" && !emojiCatalog.valid(data.emoji)) throw new BadRequestError("Invalid Emoji");
      setReaction(app, message, e.auth.id, data.emoji);
      tick(app, space, message);
    } else if (action === "recall") {
      if (message.getString("sender") !== e.auth.id) throw new ForbiddenError("Only the sender can recall");
      if (message.getBool("recalled")) return;
      message.load({ recalled: true, body: "消息已撤回", reply_to: "",
        voice_duration_ms: 0, voice_waveform: null });
      retention.removeExports(app, space.id);
      tick(app, space, message);
    } else if (action === "hide") {
      if (typeof data.hidden !== "boolean") throw new BadRequestError("Invalid visibility");
      if (message.getBool("hidden") === data.hidden) return;
      message.set("hidden", data.hidden);
      retention.removeExports(app, space.id);
      tick(app, space, message);
    } else {
      throw new NotFoundError("Unknown operation");
    }
  });
  return e.noContent(204);
}

function manageMessages(e) {
  admin(e);
  const space = active(e);
  const query = e.request.url.query();
  const expected = query.get("space");
  if (expected && expected !== space.id) throw new NotFoundError("Space unavailable");
  const term = query.get("q").trim();
  if (term.length > 80) throw new BadRequestError("Search query is too long");
  const management = require(__hooks + "/chat_admin.js");
  const selected = management.filter(space.id, query.get("type") || "all", term);
  const params = selected.params;
  let filter = selected.expression;
  const before = query.get("before");
  if (before) {
    const [created, messageId] = before.split("|");
    if (!created || !id.test(messageId || "") || before.length > 48) throw new BadRequestError("Invalid cursor");
    params.created = created;
    params.id = messageId;
    filter += " && (created < {:created} || (created = {:created} && id < {:id}))";
  }
  const rows = e.app.findRecordsByFilter("messages", filter, "-created,-id", 41, 0, params);
  return e.json(200, {items: rows.slice(0, 40).map(row => ({...row.publicExport(),
    attachment_expired: retention.expired(row), cursor: cursor(row)})), more: rows.length > 40,
    epoch: space.getInt("chat_epoch"), revision: space.getInt("chat_revision"), stats: management.stats(e.app, space.id)});
}

module.exports = { cursor, active, admin, visible, one, tick, setReaction, chat, change, manageMessages };
