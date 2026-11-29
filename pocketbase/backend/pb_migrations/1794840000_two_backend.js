migrate(
  (app) => {
    const users = app.findCollectionByNameOrId("users");
    const ownRecord = '@request.auth.id != "" && id = @request.auth.id';
    const members = '(member_a = @request.auth.id || member_b = @request.auth.id)';
    const activeSpace = '@request.auth.id != "" && closed = false && ' + members;
    const activeMember = '@request.auth.id != "" && space.closed = false && ' +
      '(space.member_a = @request.auth.id || space.member_b = @request.auth.id)';

    const spaces = new Collection({
      name: "spaces",
      type: "base",
      listRule: activeSpace,
      viewRule: activeSpace,
      fields: [
        { name: "member_a", type: "relation", collectionId: users.id, maxSelect: 1, required: true },
        { name: "member_b", type: "relation", collectionId: users.id, maxSelect: 1, required: true },
        { name: "closed", type: "bool" },
      ],
    });
    app.save(spaces);

    users.fields.add(new RelationField({ name: "space", collectionId: spaces.id, maxSelect: 1 }));
    users.listRule = null;
    users.viewRule = ownRecord;
    users.createRule = null;
    users.updateRule = null;
    users.deleteRule = null;
    users.manageRule = null;
    app.save(users);

    app.save(new Collection({
      name: "space_invites",
      type: "base",
      fields: [
        { name: "issuer", type: "relation", collectionId: users.id, maxSelect: 1, required: true },
        { name: "digest", type: "text", required: true, min: 64, max: 64, hidden: true },
        { name: "expires_at", type: "date", required: true },
        { name: "used", type: "bool" },
      ],
      indexes: [
        "CREATE UNIQUE INDEX idx_two_invite_issuer ON space_invites (issuer)",
        "CREATE UNIQUE INDEX idx_two_invite_digest ON space_invites (digest)",
      ],
    }));

    const messages = new Collection({
      name: "messages",
      type: "base",
      listRule: activeMember,
      viewRule: activeMember,
      fields: [
        { name: "space", type: "relation", collectionId: spaces.id, maxSelect: 1, required: true },
        { name: "sender", type: "relation", collectionId: users.id, maxSelect: 1, required: true },
        { name: "client_message_id", type: "text", required: true, min: 36, max: 36 },
        { name: "kind", type: "select", maxSelect: 1, required: true, values: ["text", "quick", "reaction"] },
        { name: "body", type: "text", required: true, max: 2000 },
        { name: "created", type: "autodate", onCreate: true },
      ],
      indexes: [
        "CREATE UNIQUE INDEX idx_two_message_once ON messages (space, sender, client_message_id)",
        "CREATE INDEX idx_two_space_history ON messages (space, created, id)",
      ],
    });
    app.save(messages);
    messages.fields.add(new RelationField({ name: "reply_to", collectionId: messages.id, maxSelect: 1 }));
    app.save(messages);
  },
  (app) => {
    app.delete(app.findCollectionByNameOrId("messages"));
    app.delete(app.findCollectionByNameOrId("space_invites"));
    const users = app.findCollectionByNameOrId("users");
    users.fields.removeByName("space");
    app.save(users);
    app.delete(app.findCollectionByNameOrId("spaces"));
  },
);
