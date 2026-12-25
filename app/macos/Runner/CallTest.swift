import AVFoundation
import CoreAudio
import FlutterMacOS

/// Tries the speakers and the microphone in the settings, without a call. Made
/// for CallDevicesScreen (call_devices_screen.dart).
final class CallTest: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  private static let shared = CallTest()

  static func attach(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "dispatch/call_test", binaryMessenger: messenger).setMethodCallHandler { call, result in
      let said = call.arguments as? [String: Any]
      let id = said?["id"] as? String, name = said?["name"] as? String
      switch call.method {
      case "play":
        guard let path = said?["path"] as? String else { return result(false) }
        result(shared.play(path, id: id, name: name))
      case "listen":
        shared.listen(id: id, name: name) { result($0) }
      case "level":
        result(shared.level())
      case "stop":
        shared.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  // MARK: - Speakers

  private var player: AVPlayer?

  private func play(_ path: String, id: String?, name: String?) -> Bool {
    let player = AVPlayer(url: URL(fileURLWithPath: path))
    // Nil is the usual one.
    if let id = id, id != "default" {
      guard let uid = Self.output(id: id, name: name) else { return false }
      player.audioOutputDeviceUniqueID = uid
    }
    self.player?.pause()
    self.player = player
    player.play()
    return true
  }

  /// WebRTC's id of a device can be the system's lasting one, or its number.
  private static func output(id: String, name: String?) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    let system = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
    var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return nil }
    // One device can be there twice under a name, to hear and to speak with.
    let outputs = devices.filter { device in
      var streams = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput, mElement: 0)
      var size: UInt32 = 0
      return AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr && size > 0
    }
    let found =
      outputs.first { text($0, kAudioDevicePropertyDeviceUID) == id }
      ?? outputs.first { String($0) == id }
      ?? outputs.first { name != nil && text($0, kAudioObjectPropertyName) == name }
    return found.flatMap { text($0, kAudioDevicePropertyDeviceUID) }
  }

  private static func text(_ device: AudioObjectID, _ what: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
  }

  // MARK: - Microphone

  /// Opening and closing takes a moment: not on the main thread.
  private let work = DispatchQueue(label: "dispatch.call_test")
  private let sound = DispatchQueue(label: "dispatch.call_test.sound")
  private var session: AVCaptureSession?
  private var loudest: Float = 0

  private func listen(id: String?, name: String?, done: @escaping (Bool) -> Void) {
    AVCaptureDevice.requestAccess(for: .audio) { allowed in
      self.work.async {
        self.session?.stopRunning()
        self.session = nil
        let opened = allowed && self.open(id: id, name: name)
        DispatchQueue.main.async { done(opened) }
      }
    }
  }

  private func open(id: String?, name: String?) -> Bool {
    let device: AVCaptureDevice?
    if let id = id, id != "default" {
      let all = AVCaptureDevice.DiscoverySession(
        deviceTypes: [.builtInMicrophone, .externalUnknown], mediaType: .audio, position: .unspecified
      ).devices
      device = all.first { $0.uniqueID == id } ?? all.first { $0.localizedName == name }
    } else {
      device = AVCaptureDevice.default(for: .audio)
    }
    guard let device = device, let input = try? AVCaptureDeviceInput(device: device) else { return false }
    let session = AVCaptureSession()
    let output = AVCaptureAudioDataOutput()
    output.audioSettings = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
    ]
    output.setSampleBufferDelegate(self, queue: sound)
    guard session.canAddInput(input), session.canAddOutput(output) else { return false }
    session.addInput(input)
    session.addOutput(output)
    session.startRunning()
    self.session = session
    return true
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
    let length = CMBlockBufferGetDataLength(block)
    var samples = [Int16](repeating: 0, count: length / 2)
    guard !samples.isEmpty,
      CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 2, destination: &samples) == noErr
    else { return }
    let sum = samples.reduce(Float(0)) { $0 + Float($1) * Float($1) }
    loudest = max(loudest, (sum / Float(samples.count)).squareRoot() / 32768)
  }

  /// How loud it was since the last time, from 0 to 1.
  private func level() -> Double {
    sound.sync {
      defer { loudest = 0 }
      return Double(loudest)
    }
  }

  private func stop() {
    player?.pause()
    player = nil
    work.async {
      self.session?.stopRunning()
      self.session = nil
    }
  }
}
