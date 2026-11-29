routerAdd("POST", "/internal/two-backup", (e) => {
  const key = e.request.header.get("X-Two-Backup-Key");
  const credentials = $os.getenv("CREDENTIALS_DIRECTORY");
  if (e.remoteIP() !== "127.0.0.1" || !credentials || !/^[a-f0-9]{64}$/.test(key)) {
    throw new NotFoundError();
  }
  const expected = toString($os.readFile(credentials + "/two-backup-key")).trim();
  if (!$security.equal(key, expected)) throw new NotFoundError();

  const name = e.requestInfo().body.name;
  if (typeof name !== "string" || !/^two-\d{8}T\d{6}Z\.zip$/.test(name)) {
    throw new BadRequestError("Invalid backup name");
  }
  if (e.app.settings().backups.s3.enabled) {
    throw new BadRequestError("The backup service expects a local PocketBase archive");
  }
  e.app.createBackup(e.request.context(), name);
  return e.noContent(204);
});
