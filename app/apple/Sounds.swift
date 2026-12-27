import AVFoundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// The short sounds of the games. Talks to lib/sound/sounds.dart.
enum Sounds {
  /// A few of each, as one can come while the one before is still heard. Only
  /// touched on [work].
  private static var players = [String: [AVAudioPlayer]]()
  private static let work = DispatchQueue(label: "dispatch.sounds", qos: .userInteractive)

  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/sounds", binaryMessenger: messenger).setMethodCallHandler { call, result in
      switch call.method {
      case "load":
        let all = (call.arguments as? [String: FlutterStandardTypedData]) ?? [:]
        work.async {
          for (name, bytes) in all where players[name] == nil {
            players[name] = (0..<3).compactMap { _ in try? AVAudioPlayer(data: bytes.data) }
          }
        }
        result(nil)
      case "play":
        if let said = call.arguments as? [Any], said.count == 3, let name = said[0] as? String,
          let loud = said[1] as? Double, let side = said[2] as? Double
        {
          work.async { play(name, Float(loud), Float(side)) }
        }
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func play(_ name: String, _ loud: Float, _ side: Float) {
    guard let all = players[name], let player = all.first(where: { !$0.isPlaying }) ?? all.first else { return }
    #if os(iOS)
      // Quiet when the phone is, and the user's music goes on. While people
      // talk, it stays as that needs it.
      let session = AVAudioSession.sharedInstance()
      if session.category != .playAndRecord && session.category != .ambient {
        try? session.setCategory(.ambient)
      }
    #endif
    player.volume = loud
    player.pan = side * 0.6
    player.currentTime = 0
    player.play()
  }
}
