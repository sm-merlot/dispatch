// Makes a video small enough to send: 720p. Both Xcode projects compile this
// file.
import AVFoundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Talks to lib/files/shrink.dart.
enum Video {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/video", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "shrink", let paths = call.arguments as? [String: String],
        let from = paths["from"], let to = paths["to"]
      else { return result(FlutterMethodNotImplemented) }
      let video = AVURLAsset(url: URL(fileURLWithPath: from))
      guard let export = AVAssetExportSession(asset: video, presetName: AVAssetExportPreset1280x720) else {
        return result(false)
      }
      export.outputURL = URL(fileURLWithPath: to)
      export.outputFileType = .mp4
      export.shouldOptimizeForNetworkUse = true
      // Not where it was taken.
      export.metadataItemFilter = .forSharing()
      export.exportAsynchronously {
        let ok = export.status == .completed
        DispatchQueue.main.async { result(ok) }
      }
    }
  }
}
