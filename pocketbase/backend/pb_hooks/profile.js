function profile(e) {
  if (e.request.method === "POST") {
    const raw = e.requestInfo().body.username;
    if (typeof raw !== "string" || !/^[a-zA-Z0-9_]{3,32}$/.test(raw) || !/[a-zA-Z]/.test(raw)) {
      throw new BadRequestError("用户名须为3至32位字母数字或下划线，至少包含一个字母");
    }
    const username = raw.toLowerCase();
    e.app.runInTransaction(app => {
      const existing = require(__hooks + "/timeline.js").one(app, "users",
        "username:lower = {:name} && id != {:owner}", {name: username, owner: e.auth.id});
      if (existing) throw new ApiError(409, "该用户名已被使用");
      const user = app.findRecordById("users", e.auth.id);
      user.set("username", username);
      app.save(user);
    });
  }
  return e.json(200, {username: e.app.findRecordById("users", e.auth.id).getString("username")});
}

module.exports = { profile };
