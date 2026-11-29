migrate(app => {
  const messages = app.findCollectionByNameOrId("messages");
  messages.fields.getByName("kind").values.push("voice");
  messages.fields.add(new NumberField({name: "voice_duration_ms", min: 0, onlyInt: true}));
  messages.fields.add(new JSONField({name: "voice_waveform", maxSize: 4096}));
  app.save(messages);
}, () => { throw new Error("Restore backup to reverse voice messages"); });
