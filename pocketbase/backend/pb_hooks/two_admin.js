const timeline = require(__hooks + "/timeline.js");

function createUser(e) {
  timeline.admin(e);
  const {email, password} = e.requestInfo().body;
  if (typeof email !== "string" || email.trim().length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) {
    throw new BadRequestError("请输入有效的邮箱");
  }
  if (typeof password !== "string" || Array.from(password).length < 8 ||
      encodeURIComponent(password.replace(/[\uD800-\uDFFF]/gu, "\uFFFD")).replace(/%[\da-f]{2}/gi, "x").length > 72) {
    throw new BadRequestError("密码至少 8 个字符，最多 72 字节");
  }
  const address = email.trim().toLowerCase();
  e.app.runInTransaction(app => {
    if (timeline.one(app, "users", "email:lower = {:email}", {email: address})) {
      throw new ApiError(409, "该邮箱已存在");
    }
    const user = new Record(app.findCollectionByNameOrId("users"));
    user.setEmail(address);
    user.setPassword(password);
    app.save(user);
  });
  return e.json(201, {email: address});
}

module.exports = { createUser };
