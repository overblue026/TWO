migrate(
  (app) => {
    const users = app.findCollectionByNameOrId("users");
    users.fields.add(new JSONField({ name: "quick_actions", maxSize: 4096 }));
    app.save(users);

    const spaces = app.findCollectionByNameOrId("spaces");
    const rule = '@request.auth.id != "" && space.closed = false && ' +
      '(space.member_a = @request.auth.id || space.member_b = @request.auth.id)';
    app.save(new Collection({
      name: "statuses",
      type: "base",
      listRule: rule,
      viewRule: rule,
      fields: [
        { name: "space", type: "relation", collectionId: spaces.id, maxSelect: 1, required: true },
        { name: "owner", type: "relation", collectionId: users.id, maxSelect: 1, required: true },
        { name: "emoji", type: "text", required: true, max: 16 },
        { name: "body", type: "text", required: true, max: 80 },
        { name: "expires_at", type: "date" },
        { name: "updated", type: "autodate", onCreate: true, onUpdate: true },
      ],
      indexes: ["CREATE UNIQUE INDEX idx_two_status_owner ON statuses (space, owner)"],
    }));
  },
  (app) => {
    app.delete(app.findCollectionByNameOrId("statuses"));
    const users = app.findCollectionByNameOrId("users");
    users.fields.removeByName("quick_actions");
    app.save(users);
  },
);
