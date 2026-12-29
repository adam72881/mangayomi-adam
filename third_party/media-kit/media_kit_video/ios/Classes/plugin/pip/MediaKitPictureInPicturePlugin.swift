#if canImport(Flutter)
  import AVFoundation
  import AVKit
  import Flutter
  import UIKit

  /// Flutter plugin that exposes Picture-in-Picture controls to Dart through
  /// the `com.alexmercerind/media_kit_video/pip` method and event channels.
  ///
  /// The plugin is instantiated by `MediaKitVideoPlugin.register(with:)` and
  /// receives a direct reference to the `VideoOutputManager`, so no singleton
  /// access is required.
  final class MediaKitPictureInPicturePlugin: NSObject, FlutterStreamHandler {
    static let METHOD_CHANNEL = "com.alexmercerind/media_kit_video/pip"
    static let EVENT_CHANNEL = "com.alexmercerind/media_kit_video/pip/events"

    private let outputManager: VideoOutputManager
    private var controllerBox: AnyObject?
    private var eventSink: FlutterEventSink?
    private var audioSessionConfigured: Bool = false

    init(
      registrar: FlutterPluginRegistrar,
      outputManager: VideoOutputManager
    ) {
      self.outputManager = outputManager
      super.init()

      let messenger = registrar.messenger()
      let methodChannel = FlutterMethodChannel(
        name: Self.METHOD_CHANNEL,
        binaryMessenger: messenger
      )
      let eventChannel = FlutterEventChannel(
        name: Self.EVENT_CHANNEL,
        binaryMessenger: messenger
      )
      methodChannel.setMethodCallHandler { [weak self] call, result in
        self?.handle(call, result: result)
      }
      eventChannel.setStreamHandler(self)
    }

    // MARK: - Method channel

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
      switch call.method {
      case "isSupported":
        // Picture-in-Picture is removed on iOS. Reporting unsupported keeps
        // the player from creating an AVPictureInPictureController, so
        // backgrounding cannot leave a floating player.
        result(false)
      case "isActive":
        if #available(iOS 15.0, *),
          let controller = controllerBox as? MediaKitPictureInPictureController
        {
          result(controller.isActive)
        } else {
          result(false)
        }
      case "start":
        handleStart(call.arguments, result: result)
      case "stop":
        if #available(iOS 15.0, *),
          let controller = controllerBox as? MediaKitPictureInPictureController
        {
          controller.stop()
        }
        controllerBox = nil
        result(nil)
      case "setAutoEnter":
        guard let args = call.arguments as? [String: Any],
          let enabled = args["enabled"] as? Bool
        else {
          result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
          return
        }
        if #available(iOS 15.0, *),
          let controller = controllerBox as? MediaKitPictureInPictureController
        {
          controller.setAutoEnter(enabled)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    private func handleStart(_ arguments: Any?, result: @escaping FlutterResult) {
      // Never start Picture-in-Picture. Stop a controller left over from an
      // earlier session so backgrounding cannot leave a floating player.
      if #available(iOS 15.0, *),
        let controller = controllerBox as? MediaKitPictureInPictureController
      {
        controller.stop()
      }
      controllerBox = nil
      result(false)
    }

    // MARK: - Audio session

    private func configureAudioSessionIfNeeded() {
      guard !audioSessionConfigured else { return }
      let session = AVAudioSession.sharedInstance()
      do {
        try session.setCategory(
          .playback,
          mode: .moviePlayback,
          options: [.allowAirPlay, .allowBluetoothA2DP]
        )
        try session.setActive(true)
        audioSessionConfigured = true
      } catch {
        NSLog("MediaKitPictureInPicturePlugin: AVAudioSession setup failed: \(error)")
      }
    }

    // MARK: - Helpers

    private static func readHandle(_ raw: Any?) -> Int64? {
      if let number = raw as? NSNumber { return number.int64Value }
      if let string = raw as? String { return Int64(string) }
      return nil
    }

    private static func resolveHostView() -> UIView? {
      for scene in UIApplication.shared.connectedScenes {
        guard let windowScene = scene as? UIWindowScene,
          scene.activationState == .foregroundActive
            || scene.activationState == .foregroundInactive
        else { continue }
        let keyed =
          windowScene.windows.first(where: { $0.isKeyWindow })
          ?? windowScene.windows.first
        if let window = keyed {
          return window.rootViewController?.view ?? window
        }
      }
      return nil
    }

    // MARK: - FlutterStreamHandler

    func onListen(
      withArguments arguments: Any?,
      eventSink events: @escaping FlutterEventSink
    ) -> FlutterError? {
      eventSink = events
      return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
      eventSink = nil
      return nil
    }
  }
#endif
