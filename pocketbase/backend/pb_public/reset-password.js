"use strict";

const form = document.querySelector("#reset");
const statusMessage = document.querySelector("#status");
const button = form.querySelector("button");
const token = location.hash.slice(1);

if (!/^[\w-]+\.[\w-]+\.[\w-]+$/.test(token)) {
  form.hidden = true;
  statusMessage.textContent = "重置链接无效，请重新申请密码重置。";
} else {
  history.replaceState(null, "", location.pathname);
  button.disabled = false;
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    if (button.disabled) return;
    const password = document.querySelector("#password").value;
    const passwordConfirm = document.querySelector("#confirmation").value;
    if (password !== passwordConfirm) {
      statusMessage.textContent = "两次输入的密码不同。";
      document.querySelector("#confirmation").focus();
      return;
    }

    button.disabled = true;
    statusMessage.textContent = "正在保存…";
    try {
      const response = await fetch("/api/collections/users/confirm-password-reset", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ token, password, passwordConfirm }),
        credentials: "omit",
      });
      if (response.ok) {
        form.reset();
        form.hidden = true;
        statusMessage.textContent = "密码已更新。请返回 TWO 重新登录。";
      } else if (response.status === 400) {
        statusMessage.textContent = "密码或重置链接无效。请检查密码，或重新申请重置。";
      } else {
        statusMessage.textContent = "暂时无法保存。请稍后重试。";
      }
    } catch {
      statusMessage.textContent = "连接失败。请检查网络后重试。";
    } finally {
      if (!form.hidden) button.disabled = false;
    }
  });
}
