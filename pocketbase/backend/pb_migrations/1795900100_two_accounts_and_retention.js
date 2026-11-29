migrate(app => {
  const users = app.findCollectionByNameOrId("users");
  users.fields.add(new TextField({name: "username", max: 32}));
  users.indexes.push("CREATE UNIQUE INDEX idx_two_username ON users (username COLLATE NOCASE) WHERE username != ''");
  users.passwordAuth.identityFields = ["email", "username"];
  app.save(users);
  const spaces = app.findCollectionByNameOrId("spaces");
  spaces.fields.add(new NumberField({name: "chat_epoch", min: 0, onlyInt: true}));
  app.save(spaces);
  const messages = app.findCollectionByNameOrId("messages");
  messages.fields.add(new DateField({name: "sent_at"}));
  messages.fields.add(new BoolField({name: "attachment_expired"}));
  messages.fields.add(new NumberField({name: "attachment_size", min: -1, onlyInt: true}));
  app.save(messages);
  app.db().newQuery("UPDATE messages SET sent_at = created").execute();
  for (const row of app.findRecordsByFilter("messages", "attachment != ''", "", 0, 0)) {
    let size = -1;
    try {
      size = $os.stat(app.dataDir() + "/storage/" + row.baseFilesPath() + "/" + row.getString("attachment")).size();
    } catch (_) { }
    row.set("attachment_size", size);
    app.save(row);
  }
  app.save(new Collection({name: "chat_exports", type: "base",
    viewRule: "@request.auth.id = owner && owner.space = space && space.closed = false && expires_at > @now",
    fields: [
      {name: "space", type: "relation", collectionId: spaces.id, required: true, maxSelect: 1},
      {name: "owner", type: "relation", collectionId: users.id, required: true, maxSelect: 1},
      {name: "attachment", type: "file", required: true, maxSelect: 1, protected: true, maxSize: Number.MAX_SAFE_INTEGER},
      {name: "attachment_name", type: "text", max: 255},
      {name: "expires_at", type: "date", required: true},
      {name: "chat_epoch", type: "number", min: 0, onlyInt: true},
    ]}));
}, () => { throw new Error("Restore backup to reverse accounts and retention"); });
