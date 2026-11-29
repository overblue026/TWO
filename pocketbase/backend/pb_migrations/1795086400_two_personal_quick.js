migrate((app) => {
  const config = app.findCollectionByNameOrId("two_config");
  config.fields.getByName("candidates").maxSize = 256 * 1024;
  config.fields.add(new JSONField({ name: "cities", maxSize: 4096 }));
  config.fields.add(new JSONField({ name: "automatic_actions", maxSize: 8192 }));
  app.save(config);
}, (app) => {
  const config = app.findCollectionByNameOrId("two_config");
  config.fields.removeByName("cities");
  config.fields.removeByName("automatic_actions");
  config.fields.getByName("candidates").maxSize = 16384;
  app.save(config);
});
