const timeline = require(__hooks + '/timeline.js');

function preferences(e) {
  const user = e.app.findRecordById('users', e.auth.id);
  const available = e.app.settings().smtp.enabled;
  if (e.request.method === 'POST') {
    const enabled = e.requestInfo().body.email;
    if (typeof enabled !== 'boolean') throw new BadRequestError('Invalid preference');
    if (enabled && !available) throw new BadRequestError('邮件服务尚未配置');
    user.set('email_notifications', enabled);
    e.app.save(user);
  }
  return e.json(200, {email: user.getBool('email_notifications'), emailAvailable: available});
}

function inbox(e) {
  const space = timeline.active(e);
  const query = e.request.url.query();
  if (query.get('space') !== space.id) throw new NotFoundError('Space changed');
  const since = query.get('since');
  if (since && !/^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}Z\|[a-z0-9]{15}$/.test(since)) throw new BadRequestError('Invalid cursor');
  const filter = timeline.visible + ' && recalled = false && sender != {:owner}';
  const params = {space: space.id, owner: e.auth.id};
  if (!since) {
    const latest = e.app.findRecordsByFilter('messages', filter, '-created,-id', 1, 0, params)[0];
    return e.json(200, {cursor: latest ? timeline.cursor(latest) : new Date().toISOString().replace('T',' ') + '|000000000000000', items: []});
  }
  const [date, id] = since.split('|');
  const rows = e.app.findRecordsByFilter('messages', filter + ' && (created > {:date} || (created = {:date} && id > {:id}))', 'created,id', 40, 0, {...params, date, id});
  return e.json(200, {cursor: rows.length ? timeline.cursor(rows[rows.length - 1]) : since,
    items: rows.map(row => ({id: row.id, body: row.getString('body').slice(0, 120)}))});
}

function enqueue(app, space, message, sender) {
  const recipient = space.getString('member_a') === sender ? space.getString('member_b') : space.getString('member_a');
  if (!app.findRecordById('users', recipient).getBool('email_notifications')) return;
  const record = new Record(app.findCollectionByNameOrId('notification_mail'));
  record.load({recipient, message: message.id});
  app.save(record);
}

function deliver(app) {
  if (!app.settings().smtp.enabled) return;
  const groups = {};
  for (const queued of app.findRecordsByFilter('notification_mail', '', 'created,id', 0, 0)) {
    let valid = false;
    let user;
    try {
      user = app.findRecordById('users', queued.getString('recipient'));
      const message = app.findRecordById('messages', queued.getString('message'));
      const space = app.findRecordById('spaces', message.getString('space'));
      valid = user.getBool('email_notifications') && !space.getBool('closed') &&
        user.getString('space') === space.id && !message.getBool('hidden') && !message.getBool('recalled');
    } catch (_) {}
    if (!valid) { app.delete(queued); continue; }
    (groups[user.id] ||= {user, records: []}).records.push(queued);
  }
  for (const group of Object.values(groups)) {
    const latest = app.findRecordsByFilter('messages',
      'space = {:space} && sender != {:recipient} && kind != "reaction"',
      '-created,-id', 1, 0, {space: group.user.getString('space'), recipient: group.user.id})[0];
    if (latest && Date.now() - new Date(latest.getString('created').replace(' ', 'T')).getTime() < 120000) continue;
    try {
      const summary = '对方向你发送了 ' + group.records.length + ' 条新消息。';
      const configuredHome = $os.getenv('TWO_WEB_URL') || 'https://two.example.invalid/';
      const home = configuredHome.endsWith('/') ? configuredHome : configuredHome + '/';
      app.newMailClient().send(new MailerMessage({
        from: {address: app.settings().meta.senderAddress, name: app.settings().meta.senderName},
        to: [{address: group.user.email()}], subject: 'TWO · 有新消息',
        text: summary + '\n\n打开 TWO 查看：' + home,
        html: `<!doctype html>
<html lang="zh-CN">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"></head>
<body style="margin:0;background:#003153;color:#ffffff;font-family:Arial,'PingFang SC','Microsoft YaHei',sans-serif">
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#003153" style="background:#003153">
  <tr><td align="center" style="padding:32px 16px">
    <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="max-width:440px">
      <tr><td style="padding:0 0 16px;font-size:18px;font-weight:bold;color:#ffffff">
        <img src="${home}icons/Icon-192.png" width="36" height="36" alt="" style="border:0;border-radius:10px;vertical-align:middle">
        <span style="padding-left:8px;vertical-align:middle">TWO</span>
      </td></tr>
      <tr><td bgcolor="#144a70" style="padding:24px;background:#144a70;border-radius:24px">
        <h1 style="margin:0 0 8px;color:#ffffff;font-size:25px;line-height:1.3">有新消息</h1>
        <p style="margin:0 0 20px;color:#b0c4de;font-size:16px;line-height:1.6">${summary}</p>
        <table role="presentation" cellspacing="0" cellpadding="0"><tr>
          <td bgcolor="#b0c4de" style="background:#b0c4de;border-radius:24px">
            <a href="${home}" style="display:inline-block;padding:12px 22px;color:#003153;font-size:16px;line-height:20px;font-weight:bold;text-decoration:none">打开 TWO</a>
          </td>
        </tr></table>
      </td></tr>
    </table>
  </td></tr>
</table>
</body></html>`,
      }));
      for (const record of group.records) app.delete(record);
    } catch (_) { app.logger().warn('TWO message email delivery failed; queued for retry'); }
  }
}
module.exports = {preferences, inbox, enqueue, deliver};
