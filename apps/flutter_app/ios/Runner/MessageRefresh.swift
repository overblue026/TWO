import BackgroundTasks
import Flutter
import Security
import UIKit
import UserNotifications

@MainActor
final class MessageRefresh: NSObject, UNUserNotificationCenterDelegate, UIDocumentPickerDelegate {
  private var exportContinuation: CheckedContinuation<Bool, Never>?
  private var exporting = false
  private struct Session: Codable, Equatable {
    let url: URL
    let token: String
    let space: String
    var cursor: String

    func matches(_ other: Session) -> Bool {
      url == other.url && token == other.token && space == other.space
    }
  }

  private struct Inbox: Decodable {
    struct Message: Decodable { let id: String }
    let cursor: String
    let items: [Message]
  }

  private let identifier = "two.overblue.cn.message-refresh"
  private let alerts = ["two-messages", "two-test"]
  private let center = UNUserNotificationCenter.current()
  private var configuration = 0
  private var registered = false

  private var key: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: identifier,
     kSecAttrAccount as String: "inbox"]
  }

  private func load() -> Session? {
    var query = key
    query[kSecReturnData as String] = true
    var data: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &data) == errSecSuccess,
          let bytes = data as? Data else { return nil }
    return try? JSONDecoder().decode(Session.self, from: bytes)
  }

  private func store(_ session: Session) -> Bool {
    guard let bytes = try? JSONEncoder().encode(session) else { return false }
    let fields = [kSecValueData as String: bytes,
                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as [String: Any]
    let status = SecItemUpdate(key as CFDictionary, fields as CFDictionary)
    if status != errSecItemNotFound { return status == errSecSuccess }
    return SecItemAdd(key.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess
  }

  func register() {
    center.delegate = self
    registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) {
      [weak self] task in
      guard let refresh = task as? BGAppRefreshTask else {
        task.setTaskCompleted(success: false)
        return
      }
      Task { @MainActor in
        guard let self else { refresh.setTaskCompleted(success: false); return }
        self.run(refresh)
      }
    }
  }

  func attach(to messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "two/device", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        Task { @MainActor in
          guard let self else { result(false); return }
          switch call.method {
          case "voiceAwake":
            UIApplication.shared.isIdleTimerDisabled = call.arguments as? Bool ?? false
            result(true)
          case "notifications":
            result(await self.configure(call.arguments as? [String: Any] ?? [:]))
          case "testNotification":
            result(await self.show(id: "two-test", title: "TWO", body: "通知测试成功。"))
          case "showMessage":
            let args = call.arguments as? [String: Any] ?? [:]
            result(await self.show(id: "two-messages", title: "TWO · 新消息", body: args["body"] as? String ?? "打开 TWO 查看聊天。"))
          case "saveAttachment":
            result(await self.saveAttachment(call.arguments as? [String: Any] ?? [:]))
          default: result(FlutterMethodNotImplemented)
          }
        }
      }
  }

  private func clearAlerts() {
    center.removePendingNotificationRequests(withIdentifiers: alerts)
    center.removeDeliveredNotifications(withIdentifiers: alerts)
  }

  private func saveAttachment(_ args: [String: Any]) async -> Bool {
    guard !exporting,
          let address = args["url"] as? String, let url = URL(string: address),
          url.scheme == "https", let name = args["name"] as? String else { return false }
    exporting = true
    defer { exporting = false }
    do {
      let (temporary, response) = try await URLSession.shared.download(from: url)
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let destination = directory.appendingPathComponent((name as NSString).lastPathComponent)
      try FileManager.default.moveItem(at: temporary, to: destination)
      defer { try? FileManager.default.removeItem(at: directory) }
      guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows }).first(where: { $0.isKeyWindow }),
            var presenter = window.rootViewController else { return false }
      while let presented = presenter.presentedViewController { presenter = presented }
      return await withCheckedContinuation { continuation in
        exportContinuation = continuation
        let picker = UIDocumentPickerViewController(forExporting: [destination], asCopy: true)
        picker.delegate = self
        presenter.present(picker, animated: true)
      }
    } catch { return false }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    exportContinuation?.resume(returning: !urls.isEmpty)
    exportContinuation = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    exportContinuation?.resume(returning: false)
    exportContinuation = nil
  }

  private func disable() -> Bool {
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    clearAlerts()
    let status = SecItemDelete(key as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }

  private func permitted() async -> Bool {
    let status = await center.notificationSettings().authorizationStatus
    return status == .authorized || status == .provisional || status == .ephemeral
  }

  private func configure(_ args: [String: Any]) async -> Bool {
    configuration += 1
    let version = configuration
    guard args["enabled"] as? Bool == true else { return disable() }
    guard let address = args["url"] as? String, let url = URL(string: address),
          url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
          let token = args["token"] as? String, !token.isEmpty,
          let space = args["space"] as? String, !space.isEmpty else { return false }

    if args["request"] as? Bool == true {
      _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }
    let allowed = await permitted()
    guard version == configuration else { return false }
    guard allowed else { _ = disable(); return false }

    var next = Session(url: url, token: token, space: space, cursor: "")
    let previous = load()
    if let previous, previous.matches(next) {
      let read = args["read"] as? String ?? ""
      next.cursor = previous.cursor.isEmpty ? "" : max(previous.cursor, read)
    } else {
      clearAlerts()
    }
    if previous != next && !store(next) { return false }
    if next.cursor.isEmpty { _ = await refresh(next, notify: false) }
    await schedule()
    return load()?.matches(next) == true
  }

  private func schedule() async {
    guard registered else { return }
    let pending = await BGTaskScheduler.shared.pendingTaskRequests()
    guard load() != nil, !pending.contains(where: { $0.identifier == identifier }) else { return }
    let request = BGAppRefreshTaskRequest(identifier: identifier)
    request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    // The system may decline when Background App Refresh is off.
    try? BGTaskScheduler.shared.submit(request)
  }

  private func run(_ task: BGAppRefreshTask) {
    let work = Task {
      defer { task.expirationHandler = nil }
      guard let session = load() else { task.setTaskCompleted(success: true); return }
      await schedule()
      guard await permitted() else {
        if load()?.matches(session) == true { _ = disable() }
        task.setTaskCompleted(success: true)
        return
      }
      let ok = await refresh(session, notify: true)
      task.setTaskCompleted(success: ok)
    }
    task.expirationHandler = { work.cancel() }
  }

  private func refresh(_ session: Session, notify: Bool) async -> Bool {
    let endpoint = session.url.appendingPathComponent("api/two/notifications")
    guard var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { return false }
    parts.queryItems = [URLQueryItem(name: "space", value: session.space),
                        URLQueryItem(name: "since", value: session.cursor)]
    guard let url = parts.url else { return false }
    var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
    request.setValue(session.token, forHTTPHeaderField: "Authorization")
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      try Task.checkCancellation()
      guard let status = (response as? HTTPURLResponse)?.statusCode,
            let current = load(), current.matches(session) else { return false }
      if [401, 403, 404].contains(status) { return disable() }
      guard status == 200 else { return false }
      let inbox = try JSONDecoder().decode(Inbox.self, from: data)
      guard inbox.cursor > current.cursor else { return true }
      if notify && !session.cursor.isEmpty && !inbox.items.isEmpty &&
          UIApplication.shared.applicationState != .active {
        // Avoid showing an already-read batch if the foreground cursor changed while fetching.
        if current.cursor == session.cursor {
          let posted = await show(id: "two-messages", title: "TWO · 新消息", body: "打开 TWO 查看聊天。")
          guard posted else { return false }
        } else {
          return false
        }
      }
      guard var latest = load(), latest.matches(session) else { return false }
      latest.cursor = max(latest.cursor, inbox.cursor)
      return store(latest)
    } catch {
      return false
    }
  }

  private func show(id: String, title: String, body: String) async -> Bool {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    do {
      try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
      return true
    } catch {
      return false
    }
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .sound]
  }
}
