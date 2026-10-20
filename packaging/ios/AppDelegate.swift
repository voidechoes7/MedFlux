import Flutter
import UIKit
import UniformTypeIdentifiers

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIDocumentPickerDelegate {
  private var pendingFolderResult: FlutterResult?
  private var scopedDirectories: [String: URL] = [:]
  private var contentChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(
      application,
      didFinishLaunchingWithOptions: launchOptions
    )
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "app.neoqbank.next/content_tree",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handleContentCall(call, result: result)
    }
    contentChannel = channel
  }

  private func handleContentCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickDirectory":
      guard pendingFolderResult == nil else {
        result(FlutterError(
          code: "picker_busy",
          message: "The folder picker is already open.",
          details: nil
        ))
        return
      }
      guard let presenter = presentingViewController() else {
        result(FlutterError(
          code: "picker_unavailable",
          message: "iPhone could not open the folder picker.",
          details: nil
        ))
        return
      }
      pendingFolderResult = result
      let picker = UIDocumentPickerViewController(
        forOpeningContentTypes: [UTType.folder],
        asCopy: false
      )
      picker.delegate = self
      picker.allowsMultipleSelection = false
      picker.modalPresentationStyle = .formSheet
      presenter.present(picker, animated: true)

    case "close":
      guard
        let arguments = call.arguments as? [String: Any],
        let sourceId = arguments["sourceId"] as? String
      else {
        result(FlutterError(
          code: "invalid_source",
          message: "The selected folder authorization is invalid.",
          details: nil
        ))
        return
      }
      if let url = scopedDirectories.removeValue(forKey: sourceId) {
        url.stopAccessingSecurityScopedResource()
      }
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentingViewController() -> UIViewController? {
    let activeWindow = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .filter { $0.activationState == .foregroundActive }
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
    var controller = activeWindow?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let callback = pendingFolderResult else { return }
    pendingFolderResult = nil
    guard let url = urls.first else {
      callback(nil)
      return
    }
    guard url.startAccessingSecurityScopedResource() else {
      callback(FlutterError(
        code: "folder_access_denied",
        message: "iPhone did not grant access to that folder. Select it again and tap Open.",
        details: nil
      ))
      return
    }

    let sourceId = UUID().uuidString
    scopedDirectories[sourceId] = url
    callback([
      "sourceId": sourceId,
      "path": url.path
    ])
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard let callback = pendingFolderResult else { return }
    pendingFolderResult = nil
    callback(nil)
  }

  deinit {
    for url in scopedDirectories.values {
      url.stopAccessingSecurityScopedResource()
    }
  }
}
