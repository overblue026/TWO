routerAdd('GET', '/api/two/preferences', e => require(__hooks + '/notifications.js').preferences(e), $apis.requireAuth('users'));
routerAdd('POST', '/api/two/preferences', e => require(__hooks + '/notifications.js').preferences(e), $apis.requireAuth('users'));
routerAdd('GET', '/api/two/notifications', e => require(__hooks + '/notifications.js').inbox(e), $apis.requireAuth('users'));
cronAdd('two-mail-notifications', '* * * * *', () => require(__hooks + '/notifications.js').deliver($app));
