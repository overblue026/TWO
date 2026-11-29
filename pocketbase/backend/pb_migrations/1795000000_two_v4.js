migrate((app) => {
  const users = app.findCollectionByNameOrId("users");
  const spaces = app.findCollectionByNameOrId("spaces");
  const messages = app.findCollectionByNameOrId("messages");
  const relation = (name, collection) => ({
    name, type: "relation", collectionId: collection.id, required: true, maxSelect: 1,
  });
  const create = (name, fields, indexes = []) =>
    app.save(new Collection({ name, type: "base", fields, indexes }));

  spaces.fields.add(new NumberField({ name: "chat_revision", min: 0, onlyInt: true }));
  spaces.fields.add(new DateField({ name: "unread_since" }));
  app.save(spaces);
  app.db().newQuery("UPDATE spaces SET unread_since = {:date}")
    .bind({date: new Date().toISOString().replace("T", " ")}).execute();
  for (const name of ["hidden", "recalled"]) messages.fields.add(new BoolField({ name }));
  messages.fields.add(new NumberField({ name: "revision", min: 0, onlyInt: true }));
  messages.listRule += " && hidden = false";
  messages.viewRule += " && hidden = false";
  messages.indexes = [...messages.indexes, "CREATE INDEX idx_two_chat_changes ON messages (space, revision)"];
  app.save(messages);

  create("message_reactions", [
    relation("message", messages), relation("owner", users),
    { name: "emoji", type: "text", required: true, max: 32 },
  ], ["CREATE UNIQUE INDEX idx_two_reaction ON message_reactions (message, owner)"]);
  create("chat_reads", [
    relation("space", spaces), relation("reader", users),
    { name: "cursor", type: "text", required: true, max: 48 },
  ], ["CREATE UNIQUE INDEX idx_two_reader ON chat_reads (space, reader)"]);

  const reactions = app.findCollectionByNameOrId("message_reactions");
  for (const old of app.findRecordsByFilter("messages", "kind = 'reaction' && reply_to != ''", "created,id", 0, 0)) {
    const message = old.getString("reply_to");
    const owner = old.getString("sender");
    const emoji = old.getString("body");
    if (emoji.length > 32) continue;
    const target = app.findRecordById("messages", message);
    if (target.getString("space") !== old.getString("space") || target.getString("kind") === "reaction") continue;
    const saved = app.findRecordsByFilter("message_reactions", "message = {:message} && owner = {:owner}", "", 1, 0, { message, owner })[0];
    const record = saved || new Record(reactions);
    record.load({ message, owner, emoji });
    app.save(record);
  }

  create("two_config", [
    {name: "published", type: "json", maxSize: 4096},
    {name: "candidates", type: "json", maxSize: 16384},
    {name: "ai", type: "json", maxSize: 4096},
    {name: "ciphertext", type: "text", max: 4096, hidden: true},
    {name: "revision", type: "number", min: 0, onlyInt: true},
    {name: "next_run", type: "date"},
  ]);
  const config = new Record(app.findCollectionByNameOrId("two_config"));
  const candidates = [["👀","在干嘛？"],["🥱","我好累"],["🫂","想要抱抱"],["💭","想到你了"],["☕","有空聊聊"],["🌙","晚安"]]
    .map(([emoji, label]) => ({ emoji, label }));
  config.set("id", "twoappsettings1");
  config.load({ candidates, published: candidates.slice(0, 4), ai: { enabled: false, auto: false, hours: 1, temperature: 0.4, max_tokens: 512, model: "" } });
  app.save(config);

  create("ai_threads", [relation("space", spaces), relation("owner", users)],
    ["CREATE UNIQUE INDEX idx_two_ai_thread ON ai_threads (space, owner)"]);
  create("ai_turns", [
    relation("thread", app.findCollectionByNameOrId("ai_threads")),
    { name: "request_id", type: "text", required: true, max: 36 },
    { name: "question", type: "text", required: true, max: 2000 },
    { name: "answer", type: "text", max: 16000 },
    { name: "state", type: "select", values: ["pending", "ok", "error"], maxSelect: 1, required: true },
    { name: "created", type: "autodate", onCreate: true },
  ], ["CREATE UNIQUE INDEX idx_two_ai_request ON ai_turns (thread, request_id)", "CREATE INDEX idx_two_ai_history ON ai_turns (thread, created, id)"]);
  create("ai_usage", [
    {name: "day", type: "text", required: true, max: 10},
    {name: "feature", type: "text", required: true, max: 16},
    {name: "model", type: "text", required: true, max: 128},
    {name: "status", type: "number", onlyInt: true},
    {name: "input", type: "number", onlyInt: true},
    {name: "output", type: "number", onlyInt: true},
  ], ["CREATE INDEX idx_two_ai_usage ON ai_usage (day, model, feature)"]);
}, () => {
  throw new Error("Restore the v0.3 backup to reverse this migration");
});
