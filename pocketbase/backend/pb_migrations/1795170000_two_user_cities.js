migrate((app) => {
  const users = app.findCollectionByNameOrId("users");
  users.fields.add(new JSONField({ name: "city", maxSize: 1024, hidden: true }));
  app.save(users);
  const config = app.findRecordById("two_config", "twoappsettings1");
  const cities = JSON.parse(config.getString("cities") || "null") || {};
  for (const user of app.findRecordsByFilter("users", "", "", 0, 0)) {
    if (!cities[user.id]) continue;
    user.set("city", cities[user.id]);
    app.save(user);
  }
}, (app) => {
  const users = app.findCollectionByNameOrId("users");
  users.fields.removeByName("city");
  app.save(users);
});
