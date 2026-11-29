migrate(app => {
  const messages = app.findCollectionByNameOrId("messages");
  const file = messages.fields.getByName("attachment");
  // Zero restores PocketBase's default limit, so use the field's numeric ceiling.
  file.maxSize = Number.MAX_SAFE_INTEGER;
  file.mimeTypes = [];
  app.save(messages);
}, () => { throw new Error("Restore backup to reverse file settings"); });
