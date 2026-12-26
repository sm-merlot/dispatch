import CoreImage
import Vision

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Finds who or what is in front in a picture, on the device. Talks to
/// lib/stickers/cut.dart.
enum Cutout {
  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/cutout", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard #available(iOS 17.0, macOS 14.0, *) else {
        return result(call.method == "can" ? false : FlutterError(code: "old", message: nil, details: nil))
      }
      switch call.method {
      case "can": result(true)
      case "cut":
        guard let bytes = (call.arguments as? FlutterStandardTypedData)?.data else {
          return result(FlutterError(code: "failed", message: nil, details: nil))
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let masks = try? cut(bytes)
          DispatchQueue.main.async {
            if let masks {
              result(masks.map { FlutterStandardTypedData(bytes: $0) })
            } else {
              result(FlutterError(code: "failed", message: nil, details: nil))
            }
          }
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  /// For each one a byte a pixel, as large as the picture.
  @available(iOS 17.0, macOS 14.0, *)
  private static func cut(_ picture: Data) throws -> [Data] {
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(data: picture)
    try handler.perform([request])
    guard let found = request.results?.first else { return [] }
    return try found.allInstances.map { one in
      let mask = try found.generateScaledMaskForImage(forInstances: IndexSet(integer: one), from: handler)
      CVPixelBufferLockBaseAddress(mask, .readOnly)
      defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
      let (width, height, row) = (CVPixelBufferGetWidth(mask), CVPixelBufferGetHeight(mask), CVPixelBufferGetBytesPerRow(mask))
      guard let base = CVPixelBufferGetBaseAddress(mask), CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent32Float else {
        throw CocoaError(.coderInvalidValue)
      }
      var bytes = [UInt8](repeating: 0, count: width * height)
      for y in 0..<height {
        let line = base.advanced(by: y * row).assumingMemoryBound(to: Float32.self)
        for x in 0..<width { bytes[y * width + x] = UInt8(max(0, min(1, line[x])) * 255) }
      }
      return Data(bytes)
    }
  }
}
