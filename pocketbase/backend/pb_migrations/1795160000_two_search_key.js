migrate((app) => {
  const config = app.findCollectionByNameOrId("two_config");
  config.fields.add(new TextField({ name: "search_ciphertext", max: 4096, hidden: true }));
  app.save(config);
}, (app) => {
  const config = app.findCollectionByNameOrId("two_config");
  config.fields.removeByName("search_ciphertext");
  app.save(config);
});
