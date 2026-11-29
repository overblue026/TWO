migrate(app => {
  const users = app.findCollectionByNameOrId('users');
  users.fields.add(new BoolField({name: 'email_notifications', hidden: true}));
  app.save(users);
  const statuses = app.findCollectionByNameOrId('statuses');
  statuses.fields.getByName('emoji').max = 64;
  app.save(statuses);
  app.save(new Collection({name: 'notification_mail', type: 'base', fields: [
    {name: 'recipient', type: 'relation', collectionId: users.id, required: true, maxSelect: 1},
    {name: 'message', type: 'relation', collectionId: app.findCollectionByNameOrId('messages').id, required: true, maxSelect: 1},
    {name: 'created', type: 'autodate', onCreate: true},
  ], indexes: ['CREATE UNIQUE INDEX idx_two_mail ON notification_mail (recipient,message)']}));
}, () => { throw new Error('Restore backup to reverse notification migration'); });
