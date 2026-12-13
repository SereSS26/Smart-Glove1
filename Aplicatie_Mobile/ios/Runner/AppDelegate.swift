import Flutter
import ImageIO
import UIKit
import Vision
// Pentru FlutterLocalNotificationsPlugin.setPluginRegistrantCallback (butoanele din notificări).
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Notificările (reminderele, alertele) apar și cu aplicația deschisă, iar apăsările ajung în aplicație.
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    // „Am luat” / „Amână” din notificare rulează și cu aplicația închisă: pluginurile trebuie
    // înregistrate și pentru motorul din fundal.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // Apple Vision nativ pentru OCR și coduri QR/DataMatrix/bare pe iOS (evită crash-ul MLKit sub SPM).
    let visionChannel = FlutterMethodChannel(
      name: "ro.manusa.app/ios_vision",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    visionChannel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any],
            let path = args["path"] as? String else {
        result(FlutterError(code: "INVALID_ARGS", message: "Missing image path", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        switch call.method {
        case "recognizeText":
          AppDelegate.recognizeText(path: path, result: result)
        case "detectBarcodes":
          AppDelegate.detectBarcodes(path: path, result: result)
        default:
          DispatchQueue.main.async { result(FlutterMethodNotImplemented) }
        }
      }
    }
  }

  private static func cgOrientation(_ orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
    switch orientation {
    case .up: return .up
    case .down: return .down
    case .left: return .left
    case .right: return .right
    case .upMirrored: return .upMirrored
    case .downMirrored: return .downMirrored
    case .leftMirrored: return .leftMirrored
    case .rightMirrored: return .rightMirrored
    @unknown default: return .up
    }
  }

  private static func recognizeText(path: String, result: @escaping FlutterResult) {
    guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
      DispatchQueue.main.async {
        result(FlutterError(code: "LOAD_FAILED", message: "Could not load image", details: nil))
      }
      return
    }
    let request = VNRecognizeTextRequest { req, error in
      if let error = error {
        DispatchQueue.main.async {
          result(FlutterError(code: "OCR_ERROR", message: error.localizedDescription, details: nil))
        }
        return
      }
      let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
      let sorted = observations.sorted { a, b in
        let ay = 1.0 - a.boundingBox.midY
        let by = 1.0 - b.boundingBox.midY
        if abs(ay - by) < 0.025 {
          return a.boundingBox.minX < b.boundingBox.minX
        }
        return ay < by
      }
      var lines: [String] = []
      var confSum: Double = 0
      var confCount = 0
      for obs in sorted {
        if let best = obs.topCandidates(1).first {
          let trimmed = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
          if !trimmed.isEmpty {
            lines.append(trimmed)
            confSum += Double(best.confidence)
            confCount += 1
          }
        }
      }
      let avgConf: Any = confCount > 0 ? (confSum / Double(confCount)) * 100.0 : NSNull()
      DispatchQueue.main.async {
        result(["text": lines.joined(separator: "\n"), "confidence": avgConf])
      }
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true

    let handler = VNImageRequestHandler(
      cgImage: cgImage,
      orientation: cgOrientation(image.imageOrientation),
      options: [:]
    )
    do {
      try handler.perform([request])
    } catch {
      DispatchQueue.main.async {
        result(FlutterError(code: "OCR_PERFORM_ERROR", message: error.localizedDescription, details: nil))
      }
    }
  }

  private static func detectBarcodes(path: String, result: @escaping FlutterResult) {
    guard let image = UIImage(contentsOfFile: path), let cgImage = image.cgImage else {
      DispatchQueue.main.async { result([String]()) }
      return
    }
    let request = VNDetectBarcodesRequest { req, _ in
      let observations = (req.results as? [VNBarcodeObservation]) ?? []
      var codes: [String] = []
      for obs in observations {
        if let val = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !val.isEmpty {
          codes.append(val)
          if codes.count >= 16 { break }
        }
      }
      DispatchQueue.main.async { result(codes) }
    }
    request.symbologies = [.qr, .dataMatrix, .ean13, .ean8, .upce, .code128]

    let handler = VNImageRequestHandler(
      cgImage: cgImage,
      orientation: cgOrientation(image.imageOrientation),
      options: [:]
    )
    do {
      try handler.perform([request])
    } catch {
      DispatchQueue.main.async { result([String]()) }
    }
  }
}
