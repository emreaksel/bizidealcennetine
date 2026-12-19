import UIKit
import Flutter
#if canImport(AlarmKit)
import AlarmKit
import AVFoundation
import SwiftUI
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let messenger = registrar(forPlugin: "WakeAlarm")?.messenger() {
      FlutterMethodChannel(name: "atesi_ask/wake", binaryMessenger: messenger)
        .setMethodCallHandler { call, result in
          #if canImport(AlarmKit)
          if #available(iOS 26.0, *) {
            Task { @MainActor in
              do { result(try await WakeAlarm.handle(call)) }
              catch {
                result(FlutterError(code: "wake", message: "Alarm işlemi tamamlanamadı. İzni ve ses dosyasını kontrol edin.", details: nil))
              }
            }
            return
          }
          #endif
          result(nil)
        }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
private struct WakeMetadata: AlarmMetadata {}

@available(iOS 26.0, *)
@MainActor private enum WakeAlarm {
  static let manager = AlarmManager.shared
  static let defaults = UserDefaults.standard
  static let testID = UUID(uuidString: "AB031C1F-B016-4251-8FEC-BB806D9D4894")!
  static let folder = URL.libraryDirectory.appendingPathComponent("Sounds")
  static var preview: AVAudioPlayer?
  enum Failure: Error { case audio, invalid }

  nonisolated static func extract(_ data: Data, to destination: URL) throws {
    let src = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
    defer { try? FileManager.default.removeItem(at: src) }
    try data.write(to: src)
    let input = try AVAudioFile(forReading: src)
    let format = input.processingFormat
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(25 * format.sampleRate))
      else { throw Failure.audio }
    try input.read(into: buffer, frameCount: buffer.frameCapacity)
    guard buffer.frameLength > 0 else { throw Failure.audio }
    let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM,
      AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false]
    let output = try AVAudioFile(forWriting: destination, settings: settings)
    try output.write(from: buffer)
  }

  static func remove(_ id: UUID?) throws {
    if let id, try manager.alarms.contains(where: { $0.id == id }) {
      try manager.cancel(id: id)
    }
  }

  static func handle(_ call: FlutterMethodCall) async throws -> Any? {
    var state = defaults.dictionary(forKey: "wake") ?? ["hour": 7, "minute": 0, "days": [Int](), "volume": 85]
    let previous = (state["id"] as? String).flatMap(UUID.init(uuidString:))
    let old = (state["file"] as? String).map { folder.appendingPathComponent($0) }
    switch call.method {
    case "preview":
      preview?.stop()
      let args = call.arguments as? [String: Any]
      let player: AVAudioPlayer
      if let data = (args?["bytes"] as? FlutterStandardTypedData)?.data {
        player = try AVAudioPlayer(data: data)
      } else if let old {
        player = try AVAudioPlayer(contentsOf: old)
      } else { throw Failure.audio }
      guard player.play() else { throw Failure.audio }
      preview = player
      DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak player] in
        player?.stop()
      }
      return true
    case "stopPreview":
      preview?.stop()
      preview = nil
      return nil
    case "status":
      let granted = manager.authorizationState == .authorized
      state["permission"] = granted ? "" : "ios"
      state["ios"] = true
      state["ready"] = old.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
      state["active"] = granted ? try manager.alarms.contains { $0.id == previous } : false
      return state
    case "permission":
      if manager.authorizationState == .denied {
        await UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
      } else { _ = try await manager.requestAuthorization() }
    case "cancel":
      if manager.authorizationState == .authorized {
        try remove(testID)
        try remove(previous)
      }
      defaults.removeObject(forKey: "wake")
      if let old { try? FileManager.default.removeItem(at: old) }
    case "test", "save":
      let test = call.method == "test"
      let args = call.arguments as? [String: Any] ?? state
      guard let hour = args["hour"] as? Int, let minute = args["minute"] as? Int,
            let days = args["days"] as? [Int], let title = args["title"] as? String,
            manager.authorizationState == .authorized else { throw Failure.invalid }
      let id = test ? testID : UUID()
      let data = (args["bytes"] as? FlutterStandardTypedData)?.data
      let file = data == nil ? old : folder.appendingPathComponent(id.uuidString + ".caf")
      guard let file else { throw Failure.audio }
      var saved = false
      defer {
        if !saved && file != old { try? FileManager.default.removeItem(at: file) }
      }
      if let data {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await Task.detached { try extract(data, to: file) }.value
      }
      guard try AVAudioFile(forReading: file).length > 0 else { throw Failure.audio }
      let weekdays: [Locale.Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
      let schedule: Alarm.Schedule
      if test {
        schedule = .fixed(Date().addingTimeInterval(30))
      } else {
        schedule = .relative(.init(time: .init(hour: hour, minute: minute),
          repeats: days.isEmpty ? .never : .weekly(days.map { weekdays[$0 - 1] })))
      }
      let alert = AlarmPresentation.Alert(title: "Uyandırma Hizmeti",
        stopButton: AlarmButton(text: "Eyvallah", textColor: .white, systemImageName: "stop.fill"),
        secondaryButton: AlarmButton(text: "5 dk ertele", textColor: .white, systemImageName: "moon.fill"),
        secondaryButtonBehavior: .countdown)
      let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
        metadata: WakeMetadata(), tintColor: .blue)
      let config = AlarmManager.AlarmConfiguration<WakeMetadata>(
        countdownDuration: .init(preAlert: nil, postAlert: 300), schedule: schedule,
        attributes: attributes, sound: .named(file.lastPathComponent))
      try remove(testID)
      _ = try await manager.schedule(id: id, configuration: config)
      if !test {
        do { try remove(previous) } catch { try? manager.cancel(id: id); throw error }
        defaults.set(["hour": hour, "minute": minute, "days": days, "volume": 85,
          "title": title, "id": id.uuidString, "file": file.lastPathComponent], forKey: "wake")
        if let old, old != file { try? FileManager.default.removeItem(at: old) }
      }
      saved = true
    default: throw Failure.invalid
    }
    return nil
  }
}
#endif
