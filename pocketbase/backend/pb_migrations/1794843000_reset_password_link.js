migrate(
  (app) => {
    const users = app.findCollectionByNameOrId("users");
    const previous = "{APP_URL}/_/#/auth/confirm-password-reset/{TOKEN}";
    if (!users.resetPasswordTemplate.body.includes(previous)) {
      throw new Error("The users password reset template has a custom link");
    }
    users.resetPasswordTemplate.body = users.resetPasswordTemplate.body.replace(
      previous,
      "{APP_URL}/reset-password.html#{TOKEN}",
    );
    app.save(users);
  },
  (app) => {
    const users = app.findCollectionByNameOrId("users");
    users.resetPasswordTemplate.body = users.resetPasswordTemplate.body.replace(
      "{APP_URL}/reset-password.html#{TOKEN}",
      "{APP_URL}/_/#/auth/confirm-password-reset/{TOKEN}",
    );
    app.save(users);
  },
);
