import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, UIDocumentPickerDelegate {
  private let downloadsChannel = "com.jpsystech.sitepluse/downloads"
  private var pendingDownloadResult: FlutterResult?
  private var pendingDownloadFile: URL?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: downloadsChannel,
        binaryMessenger: controller.binaryMessenger
      )
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "saveFileToDownloads" || call.method == "savePdfToDownloads" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard
          let arguments = call.arguments as? [String: Any],
          let fileName = arguments["fileName"] as? String,
          let typedData = arguments["bytes"] as? FlutterStandardTypedData
        else {
          result(FlutterError(code: "invalid_arguments", message: "A file name and file bytes are required.", details: nil))
          return
        }
        do {
          let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
          try typedData.data.write(to: fileURL, options: .atomic)
          self?.pendingDownloadResult = result
          self?.pendingDownloadFile = fileURL
          let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
          picker.delegate = self
          controller.present(picker, animated: true)
        } catch {
          result(FlutterError(code: "save_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
    application.registerForRemoteNotifications()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    pendingDownloadResult?(pendingDownloadFile?.lastPathComponent)
    clearPendingDownload()
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    pendingDownloadResult?(FlutterError(code: "save_cancelled", message: "Save cancelled.", details: nil))
    clearPendingDownload()
  }

  private func clearPendingDownload() {
    if let file = pendingDownloadFile {
      try? FileManager.default.removeItem(at: file)
    }
    pendingDownloadFile = nil
    pendingDownloadResult = nil
  }
}
