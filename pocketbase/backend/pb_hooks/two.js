const recordId = /^[a-z0-9]{15}$/;
const messageId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const inviteAlphabet = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";

function findOne(app, collection, filter, params) {
  return app.findRecordsByFilter(collection, filter, "", 1, 0, params)[0];
}

function unpaired(user) {
  if (user.getString("space")) throw new BadRequestError("User is already paired");
}

function currentSpace(app, userId, expectedId) {
  const user = app.findRecordById("users", userId);
  if (user.getString("space") !== expectedId) throw new NotFoundError("Space is unavailable");
  const space = app.findRecordById("spaces", expectedId);
  if (space.getBool("closed") ||
      (space.getString("member_a") !== userId && space.getString("member_b") !== userId)) {
    throw new NotFoundError("Space is unavailable");
  }
  return space;
}

function issueInvite(e) {
  const code = $security.randomStringWithAlphabet(24, inviteAlphabet);
  const expiresAt = new Date(Date.now() + 15 * 60_000).toISOString();
  e.app.runInTransaction((app) => {
    unpaired(app.findRecordById("users", e.auth.id));
    const existing = findOne(app, "space_invites", "issuer = {:issuer}", { issuer: e.auth.id });
    const invite = existing || new Record(app.findCollectionByNameOrId("space_invites"));
    invite.set("issuer", e.auth.id);
    invite.set("digest", $security.sha256(code));
    invite.set("expires_at", expiresAt);
    invite.set("used", false);
    app.save(invite);
  });
  e.response.header().set("Cache-Control", "no-store");
  return e.json(201, { code, expires_at: expiresAt });
}

function redeemInvite(e) {
  const input = e.requestInfo().body.code;
  const code = typeof input === "string" ? input.trim().toUpperCase() : "";
  if (!/^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{24}$/.test(code)) {
    throw new BadRequestError("Invite is invalid or expired");
  }

  let result;
  e.app.runInTransaction((app) => {
    const invite = findOne(app, "space_invites", "digest = {:digest} && used = false && expires_at > @now", {
      digest: $security.sha256(code),
    });
    if (!invite || invite.getString("issuer") === e.auth.id) {
      throw new BadRequestError("Invite is invalid or expired");
    }

    const issuer = app.findRecordById("users", invite.getString("issuer"));
    const recipient = app.findRecordById("users", e.auth.id);
    unpaired(issuer);
    unpaired(recipient);

    const space = new Record(app.findCollectionByNameOrId("spaces"));
    space.set("member_a", issuer.id);
    space.set("member_b", recipient.id);
    app.save(space);
    for (const user of [issuer, recipient]) {
      user.set("space", space.id);
      app.save(user);
    }

    for (const outstanding of app.findRecordsByFilter(
      "space_invites", "used = false && (issuer = {:issuer} || issuer = {:recipient})", "", 0, 0,
      { issuer: issuer.id, recipient: recipient.id },
    )) {
      outstanding.set("used", true);
      app.save(outstanding);
    }
    result = space.publicExport();
  });
  return e.json(201, result);
}

function closeSpace(e) {
  const spaceId = e.requestInfo().body.space;
  if (typeof spaceId !== "string" || !recordId.test(spaceId)) throw new BadRequestError("Invalid space");
  e.app.runInTransaction((app) => {
    const space = currentSpace(app, e.auth.id, spaceId);
    space.set("closed", true);
    app.save(space);
    for (const id of [space.getString("member_a"), space.getString("member_b")]) {
      const user = app.findRecordById("users", id);
      user.set("space", "");
      app.save(user);
    }
  });
  return e.noContent(204);
}

function sendMessage(e) {
  const input = e.requestInfo().body;
  const { space, client_message_id, kind, body, reply_to } = input;
  if (typeof space !== "string" || !recordId.test(space) ||
      typeof client_message_id !== "string" || !messageId.test(client_message_id) ||
      !["text", "quick", "reaction", "attachment", "voice"].includes(kind) ||
      typeof body !== "string" || !body.trim() || body.length > 2000 ||
      (reply_to !== undefined && (typeof reply_to !== "string" || !recordId.test(reply_to))) ||
      (kind === "reaction" && !reply_to)) {
    throw new BadRequestError("Invalid message");
  }
  const sentAt = input.sent_at === undefined ? Date.now() :
    typeof input.sent_at === "string" && /^\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d/.test(input.sent_at) ? Date.parse(input.sent_at) : NaN;
  if (!Number.isFinite(sentAt) || sentAt < 0 || sentAt > Date.now() + 300000) {
    throw new BadRequestError("Invalid send time");
  }

  const sender = e.auth.id;
  const clientId = client_message_id.toLowerCase();
  let result;
  let created = false;
  e.app.runInTransaction((app) => {
    const paired = currentSpace(app, sender, space);
    if (input.chat_epoch === undefined && paired.getInt("chat_epoch") > 0) {
      throw new ApiError(409, "Chat was reset; upgrade and resync before sending");
    }
    if (input.chat_epoch !== undefined) {
      const epoch = typeof input.chat_epoch === "string" && /^\d+$/.test(input.chat_epoch)
        ? Number(input.chat_epoch) : input.chat_epoch;
      if (!Number.isSafeInteger(epoch) || epoch < 0) throw new BadRequestError("Invalid chat epoch");
      if (epoch !== paired.getInt("chat_epoch")) throw new ApiError(409, "Chat was reset; discard the old pending message");
    }
    const existing = findOne(app, "messages",
      "space = {:space} && sender = {:sender} && client_message_id = {:clientId}",
      { space, sender, clientId },
    );
    if (existing) {
      result = existing.publicExport();
      return;
    }
    const parent = reply_to && findOne(app, "messages",
      "id = {:id} && space = {:space} && hidden = false && recalled = false && kind != 'reaction'",
      { id: reply_to, space });
    if (reply_to && !parent) {
      throw new BadRequestError("Reply target is unavailable");
    }
    const message = new Record(app.findCollectionByNameOrId("messages"));
    message.load({ space, sender, client_message_id: clientId, kind,
      body: kind === "voice" ? "[语音]" : body, reply_to: reply_to || "",
      sent_at: new Date(sentAt).toISOString() });
    if (kind === "attachment" || kind === "voice") {
      const files = e.findUploadedFiles("attachment");
      if (files.length !== 1) {
        throw new BadRequestError("请选择一个附件");
      }
      message.set("attachment", files);
      message.set("attachment_name", files[0].originalName);
      message.set("attachment_size", files[0].size);
      if (kind === "voice") {
        require(__hooks + "/voice.js").validate(message, files[0], input);
      }
    }
    const timeline = require(__hooks + "/timeline.js");
    if (kind === "reaction") {
      if (body.trim().length > 32) throw new BadRequestError("Invalid Emoji");
      app.save(message);
      timeline.setReaction(app, parent, sender, body.trim());
      timeline.tick(app, paired, parent);
    } else {
      timeline.tick(app, paired, message);
      require(__hooks + "/notifications.js").enqueue(app, paired, message, sender);
    }
    result = message.publicExport();
    created = true;
  });
  return e.json(created ? 201 : 200, result);
}

function saveStatus(e) {
  const { space, emoji, body, hours } = e.requestInfo().body;
  if (typeof space !== "string" || !recordId.test(space) ||
      typeof emoji !== "string" || !emoji.trim() || emoji.length > 64 ||
      typeof body !== "string" || !body.trim() || body.length > 80 ||
      ![0, 2, 8, 24].includes(hours)) {
    throw new BadRequestError("Invalid status");
  }
  let result;
  e.app.runInTransaction((app) => {
    currentSpace(app, e.auth.id, space);
    const status = findOne(app, "statuses", "space = {:space} && owner = {:owner}",
      { space, owner: e.auth.id }) || new Record(app.findCollectionByNameOrId("statuses"));
    status.load({
      space, owner: e.auth.id, emoji: emoji.trim(), body: body.trim(),
      expires_at: hours ? new Date(Date.now() + hours * 3600000).toISOString() : "",
    });
    app.save(status);
    result = status.publicExport();
  });
  return e.json(200, result);
}

function saveActions(e) {
  const { actions } = e.requestInfo().body;
  if (!Array.isArray(actions) || actions.length !== 6 || actions.some((action) =>
    !action || typeof action.emoji !== "string" || !action.emoji.trim() ||
    action.emoji.length > 64 || typeof action.label !== "string" ||
    !action.label.trim() || action.label.length > 24 || typeof action.enabled !== "boolean"
  )) {
    throw new BadRequestError("Invalid quick actions");
  }
  e.app.runInTransaction((app) => {
    const user = app.findRecordById("users", e.auth.id);
    user.set("quick_actions", actions.map(({ emoji, label, enabled }) => ({
      emoji: emoji.trim(), label: label.trim(), enabled,
    })));
    app.save(user);
  });
  return e.noContent(204);
}

module.exports = { issueInvite, redeemInvite, closeSpace, sendMessage, saveStatus, saveActions, currentSpace };
