// Makes a video small enough to send: 720p, cuts it, and takes pictures from it. Both
// Xcode projects compile this file.
import AVFoundation
import ImageIO

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Talks to lib/files/shrink.dart.
enum Video {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/video", binaryMessenger: messenger).setMethodCallHandler { call, result in
      if call.method == "frames", let how = call.arguments as? [String: Any],
        let from = how["from"] as? String, let count = how["count"] as? Int, let side = how["side"] as? Int
      {
        DispatchQueue.global(qos: .userInitiated).async {
          let made = frames(URL(fileURLWithPath: from), count, side).map { FlutterStandardTypedData(bytes: $0) }
          DispatchQueue.main.async { result(made) }
        }
        return
      }
      guard call.method == "shrink", let how = call.arguments as? [String: Any],
        let from = how["from"] as? String, let to = how["to"] as? String
      else { return result(FlutterMethodNotImplemented) }
      var video: AVAsset = AVURLAsset(url: URL(fileURLWithPath: from))
      if how["mute"] as? Bool == true {
        guard let silent = withoutSound(video) else { return result(false) }
        video = silent
      }
      guard let export = AVAssetExportSession(asset: video, presetName: AVAssetExportPreset1280x720) else {
        return result(false)
      }
      export.outputURL = URL(fileURLWithPath: to)
      export.outputFileType = .mp4
      export.shouldOptimizeForNetworkUse = true
      if let start = how["start"] as? Int, let end = how["end"] as? Int {
        export.timeRange = CMTimeRange(
          start: CMTime(value: CMTimeValue(start), timescale: 1000),
          end: CMTime(value: CMTimeValue(end), timescale: 1000))
      }
      // Not where it was taken.
      export.metadataItemFilter = .forSharing()
      export.exportAsynchronously {
        let ok = export.status == .completed
        DispatchQueue.main.async { result(ok) }
      }
    }
  }

  private static func frames(_ url: URL, _ count: Int, _ side: Int) -> [Data] {
    let video = AVURLAsset(url: url)
    let long = video.duration.seconds
    guard long.isFinite, long > 0 else { return [] }
    let maker = AVAssetImageGenerator(asset: video)
    maker.appliesPreferredTrackTransform = true
    maker.maximumSize = CGSize(width: side, height: side)
    return (0..<count).compactMap { i in
      // The very first is often black.
      let at = count == 1 ? min(long / 2, 1) : long * (Double(i) + 0.5) / Double(count)
      guard let frame = try? maker.copyCGImage(at: CMTime(seconds: at, preferredTimescale: 600), actualTime: nil)
      else { return nil }
      let data = NSMutableData()
      guard let to = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
      CGImageDestinationAddImage(to, frame, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
      return CGImageDestinationFinalize(to) ? data as Data : nil
    }
  }

  private static func withoutSound(_ video: AVAsset) -> AVAsset? {
    let silent = AVMutableComposition()
    guard let from = video.tracks(withMediaType: .video).first,
      let to = silent.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
      (try? to.insertTimeRange(CMTimeRange(start: .zero, duration: video.duration), of: from, at: .zero)) != nil
    else { return nil }
    // Which way up it is.
    to.preferredTransform = from.preferredTransform
    return silent
  }
}
