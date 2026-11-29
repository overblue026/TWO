routerAdd("POST", "/api/two/invites", (e) => {
  return require(`${__hooks}/two.js`).issueInvite(e);
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/two/invites/redeem", (e) => {
  return require(`${__hooks}/two.js`).redeemInvite(e);
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/two/spaces/close", (e) => {
  return require(`${__hooks}/two.js`).closeSpace(e);
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/two/messages", (e) => {
  return require(`${__hooks}/two.js`).sendMessage(e);
}, $apis.requireAuth("users"), $apis.bodyLimit(0));

routerAdd("POST", "/api/two/status", (e) => {
  return require(`${__hooks}/two.js`).saveStatus(e);
}, $apis.requireAuth("users"));

routerAdd("POST", "/api/two/quick-actions", (e) => {
  return require(`${__hooks}/two.js`).saveActions(e);
}, $apis.requireAuth("users"));
