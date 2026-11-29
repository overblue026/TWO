migrate(app => {
  const messages = app.findCollectionByNameOrId("messages");
  messages.fields.getByName("kind").values.push("attachment");
  messages.fields.add(new FileField({
    name: "attachment", maxSelect: 1, maxSize: 20 * 1024 * 1024, protected: true,
    mimeTypes: ["image/jpeg", "image/png", "image/gif", "image/webp", "image/heic", "image/heif",
      "video/mp4", "video/quicktime", "video/webm", "audio/mpeg", "audio/mp4", "audio/wav",
      "audio/x-wav", "audio/ogg", "audio/flac", "audio/aac"],
  }));
  messages.fields.add(new TextField({name: "attachment_name", max: 255}));
  messages.viewRule += " && hidden = false && recalled = false";
  app.save(messages);
}, () => { throw new Error("Restore backup to reverse attachment migration"); });
