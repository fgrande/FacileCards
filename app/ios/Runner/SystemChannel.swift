import Flutter
import UIKit
import UniformTypeIdentifiers

/// Canale `facilecards/system` per iPhone: le stesse piccole funzioni di
/// sistema che su Android stanno in MainActivity.kt (vedi
/// lib/system_settings.dart), senza plugin.
///
/// Due cose sono diverse da Android, perché iOS non le permette:
/// - app per pagare: iOS non lascia vedere le app installate, quindi c'è un
///   elenco fisso (oggi solo Satispay), con un'icona nostra;
/// - icone delle tessere in Home: al loro posto le azioni rapide sull'icona di
///   FacileCards (tenendola premuta), con le prime 4 tessere preferite.
final class SystemChannel: NSObject, UIDocumentPickerDelegate {
  static let shared = SystemChannel()

  /// Come maxArchiveBytes in lib/transfer/archive_format.dart.
  private static let maxOpenBytes: Int64 = 300 * 1024 * 1024

  private var channel: FlutterMethodChannel?

  // Selettori dei file aperti: quale e chi aspetta la risposta.
  private var savePicker: UIDocumentPickerViewController?
  private var pendingSave: FlutterResult?
  private var openPicker: UIDocumentPickerViewController?
  private var pendingOpen: (target: URL, result: FlutterResult)?

  // "Apri con FacileCards": file ricevuto da un'altra app, già copiato, tenuto
  // qui finché Flutter non lo chiede ("takeIncomingFile").
  private var incomingPath: String?
  private var incomingError: String?

  // Azione rapida toccata: tessera da aprire, tenuta qui finché Flutter non
  // la chiede ("takeShortcutCard").
  private var shortcutCard: [String: String]?
  static let quickActionType = "eu.facilecards.card"

  /// App per pagare su iPhone: identificativo (lo stesso di Android, così la
  /// scelta salvata vale uguale), nome, colore dell'icona e indirizzo per
  /// aprirla; se non è installata si apre la sua pagina sull'App Store.
  private struct PayApp {
    let id: String
    let label: String
    let color: UIColor
    let url: String
    let store: String
  }

  private static let payApps = [
    PayApp(
      id: "com.satispay.customer", label: "Satispay",
      color: UIColor(red: 0.97, green: 0.30, blue: 0.26, alpha: 1),
      url: "satispay://", store: "https://apps.apple.com/app/id790287076"),
  ]

  func register(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "facilecards/system", binaryMessenger: messenger)
    channel = ch
    ch.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result)
    }
  }

  // MARK: - Chiamate da Flutter

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "appVersion":
      result(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")

    case "openUrl":
      guard let text = args["url"] as? String, let url = URL(string: text) else {
        result(false)
        return
      }
      UIApplication.shared.open(url) { ok in result(ok) }

    // Pagina dell'app nelle Impostazioni di iOS (permesso della fotocamera).
    case "openAppSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) {
        UIApplication.shared.open(url)
      }
      result(nil)

    // Pannello di condivisione di iOS con il file e il messaggio.
    case "shareFile":
      guard let path = args["path"] as? String, let vc = topController() else {
        result(false)
        return
      }
      var items: [Any] = [URL(fileURLWithPath: path)]
      if let text = args["text"] as? String, !text.isEmpty { items.insert(text, at: 0) }
      let share = UIActivityViewController(activityItems: items, applicationActivities: nil)
      share.popoverPresentationController?.sourceView = vc.view
      vc.present(share, animated: true)
      result(true)

    // "Salva sul telefono": selettore di iOS (File), aperto dove si è salvato
    // l'ultima volta; restituisce l'indirizzo del file creato, o null.
    case "saveDocument":
      guard let path = args["path"] as? String, let name = args["name"] as? String,
        let vc = topController()
      else {
        result(nil)
        return
      }
      // Il selettore usa il nome del file: si copia col nome giusto.
      let dir = FileManager.default.temporaryDirectory.appendingPathComponent("export")
      try? FileManager.default.removeItem(at: dir)
      let named = dir.appendingPathComponent(name)
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: named)
      } catch {
        result(FlutterError(code: "write_failed", message: "Impossibile scrivere il file", details: nil))
        return
      }
      pendingSave?(nil)
      pendingSave = result
      let picker = UIDocumentPickerViewController(forExporting: [named], asCopy: true)
      if let last = args["initialUri"] as? String, let url = URL(string: last) {
        picker.directoryURL = url.deletingLastPathComponent()
      }
      picker.delegate = self
      savePicker = picker
      vc.present(picker, animated: true)

    // "Importa da file": selettore di iOS; il file scelto si copia in [path].
    case "openDocument":
      guard let path = args["path"] as? String, let vc = topController() else {
        result(false)
        return
      }
      pendingOpen?.result(false)
      pendingOpen = (URL(fileURLWithPath: path), result)
      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      if let last = args["initialUri"] as? String, let url = URL(string: last) {
        picker.directoryURL = url.deletingLastPathComponent()
      }
      picker.delegate = self
      openPicker = picker
      vc.present(picker, animated: true)

    case "takeIncomingFile":
      let path = incomingPath
      let error = incomingError
      incomingPath = nil
      incomingError = nil
      if let path {
        result(["path": path])
      } else if let error {
        result(["error": error])
      } else {
        result(nil)
      }

    // Azioni rapide (al posto delle icone in Home): le tessere da mostrare.
    case "setQuickActions":
      let cards = call.arguments as? [[String: String]] ?? []
      UIApplication.shared.shortcutItems = cards.prefix(4).compactMap { card in
        guard let id = card["id"], let name = card["name"] else { return nil }
        return UIApplicationShortcutItem(
          type: Self.quickActionType, localizedTitle: name, localizedSubtitle: nil,
          icon: UIApplicationShortcutIcon(systemImageName: "star.fill"),
          userInfo: ["id": id as NSString, "name": name as NSString])
      }
      result(nil)
    case "takeShortcutCard":
      result(shortcutCard)
      shortcutCard = nil
    // Icone fissate in Home: su iPhone non si può.
    case "canPinShortcut", "pinShortcut":
      result(false)
    case "updateShortcut", "disableShortcut":
      result(nil)

    // App per pagare: elenco fisso.
    case "payApps":
      result(Self.payApps.map(info))
    case "payAppInfo":
      let id = args["package"] as? String
      result(Self.payApps.first { $0.id == id }.map(info))
    case "openApp":
      guard let app = Self.payApps.first(where: { $0.id == args["package"] as? String }),
        let url = URL(string: app.url)
      else {
        result(false)
        return
      }
      // Prima si chiede a iOS se l'app c'è (schema in LSApplicationQueriesSchemes):
      // aprire direttamente un indirizzo che nessuna app conosce lo manda a
      // Safari, che dà errore. Se non c'è, la sua pagina sull'App Store.
      if UIApplication.shared.canOpenURL(url) {
        UIApplication.shared.open(url)
      } else if let store = URL(string: app.store) {
        UIApplication.shared.open(store)
      }
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Selettori dei file

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    if controller === savePicker {
      savePicker = nil
      pendingSave?(urls.first?.absoluteString)
      pendingSave = nil
    } else if controller === openPicker {
      openPicker = nil
      guard let pending = pendingOpen else { return }
      pendingOpen = nil
      guard let url = urls.first else {
        pending.result(false)
        return
      }
      do {
        try copyLimited(url, to: pending.target)
        pending.result(true)
      } catch {
        pending.result(FlutterError(code: "read_failed", message: "Impossibile leggere il file", details: nil))
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    if controller === savePicker {
      savePicker = nil
      pendingSave?(nil)
      pendingSave = nil
    } else if controller === openPicker {
      openPicker = nil
      pendingOpen?.result(false)
      pendingOpen = nil
    }
  }

  // MARK: - "Apri con FacileCards"

  /// File aperto da un'altra app (SceneDelegate): si copia nella cache e si
  /// avvisa Flutter, che lo chiede quando è pronto.
  func receive(_ url: URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("incoming")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let stamp = Int(Date().timeIntervalSince1970 * 1000)
    let target = dir.appendingPathComponent("ricevuto-\(stamp).facilecards")
    incomingPath = nil
    incomingError = nil
    do {
      try copyLimited(url, to: target)
      incomingPath = target.path
    } catch CopyError.tooBig {
      incomingError = "too_big"
    } catch {
      incomingError = "read_failed"
    }
    channel?.invokeMethod("incomingFile", arguments: nil)
  }

  // MARK: - Azioni rapide

  /// Tocco su un'azione rapida (SceneDelegate): si ricorda quale tessera
  /// aprire e si avvisa Flutter, che la chiede quando è pronto.
  func receive(_ item: UIApplicationShortcutItem) -> Bool {
    guard item.type == Self.quickActionType, let id = item.userInfo?["id"] as? String
    else { return false }
    shortcutCard = ["id": id, "name": item.userInfo?["name"] as? String ?? item.localizedTitle]
    channel?.invokeMethod("shortcutCard", arguments: nil)
    return true
  }

  // MARK: - Aiuti

  private func info(_ app: PayApp) -> [String: Any] {
    ["package": app.id, "label": app.label, "icon": FlutterStandardTypedData(bytes: icon(app))]
  }

  /// Icona nostra (iniziale su colore, come i loghi delle tessere): non si
  /// usano i loghi delle altre app.
  private func icon(_ app: PayApp) -> Data {
    let size = CGSize(width: 96, height: 96)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      app.color.setFill()
      UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 22).fill()
      let text = String(app.label.prefix(1)) as NSString
      let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 54, weight: .bold), .foregroundColor: UIColor.white,
      ]
      let t = text.size(withAttributes: attrs)
      text.draw(
        at: CGPoint(x: (size.width - t.width) / 2, y: (size.height - t.height) / 2),
        withAttributes: attrs)
    }
    return image.pngData() ?? Data()
  }

  private enum CopyError: Error { case tooBig }

  /// Copia [url] in [target] con un tetto alla dimensione (il file viene da fuori).
  private func copyLimited(_ url: URL, to target: URL) throws {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let size = (try url.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
    if Int64(size) > Self.maxOpenBytes { throw CopyError.tooBig }
    let fm = FileManager.default
    try? fm.removeItem(at: target)
    try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: url, to: target)
  }

  /// La schermata in primo piano, per presentarci sopra selettori e pannelli.
  private func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    var vc = window?.rootViewController
    while let presented = vc?.presentedViewController { vc = presented }
    return vc
  }
}
