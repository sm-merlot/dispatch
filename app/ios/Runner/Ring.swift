import AVFAudio
import CallKit
import Flutter
import PushKit
import UIKit
import WebRTC

/// Rings for a call with the system's own call screen, also when the phone is
/// locked or the app isn't running. Talks to lib/calls/system.dart. All on the
/// main thread.
///
/// Apple's rule: each push of this kind has to show a call at once, also one
/// that is over already, or iOS stops the app and sends it no more of them.
final class Ring: NSObject, PKPushRegistryDelegate, CXProviderDelegate {
  static let shared = Ring()

  /// As long as the other side calls, and a bit.
  private static let patience: TimeInterval = 65

  private let provider: CXProvider = {
    let how = CXProviderConfiguration()
    how.supportsVideo = true
    how.maximumCallGroups = 1
    how.maximumCallsPerCallGroup = 1
    how.supportedHandleTypes = [.generic]
    // Calling from the list of the phone app is not possible.
    how.includesCallsInRecents = false
    return CXProvider(configuration: how)
  }()
  private let controller = CXCallController()
  private var registry: PKPushRegistry?
  private var channel: FlutterMethodChannel?

  /// The calls that the system shows, with their chats.
  private var shown: [UUID: String] = [:]
  /// Which account a push was for. Empty when it didn't say.
  private var accounts: [UUID: String] = [:]
  private var answered: Set<UUID> = []
  /// Over: a late push must not ring again.
  private var past: Set<UUID> = []
  private var muted = false
  /// What happened to a call, until Dart takes it.
  private var waiting: [String: Any]?

  /// Before the launch ends: iOS may have started the app for a call.
  func launch(_ channel: FlutterMethodChannel) {
    self.channel = channel
    provider.setDelegate(self, queue: nil)
    let registry = PKPushRegistry(queue: .main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    self.registry = registry
  }

  /// From Dart. False when it is not for here.
  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) -> Bool {
    let about = call.arguments as? [String: Any]
    let id = (about?["id"] as? String ?? call.arguments as? String).flatMap(UUID.init(uuidString:))
    switch call.method {
    case "take":
      result(waiting)
      waiting = nil
    case "rings":
      guard let id, let chat = about?["chat"] as? String else { result(false); break }
      report(id, chat: chat, name: about?["name"] as? String ?? chat, video: about?["video"] as? Bool ?? false) { result($0) }
    case "answering":
      // Picked up in the app: the system's screen has to know.
      if let id, shown[id] != nil, answered.insert(id).inserted {
        controller.request(CXTransaction(action: CXAnswerCallAction(call: id))) { error in
          if let error { NSLog("The call can't be answered: %@", error.localizedDescription) }
        }
      }
      result(nil)
    case "ended":
      if let id { over(id, .remoteEnded) }
      result(nil)
    case "muted":
      let on = call.arguments as? Bool ?? false
      if on != muted, let id = answered.first {
        muted = on
        controller.request(CXTransaction(action: CXSetMutedCallAction(call: id, muted: on))) { _ in }
      }
      result(nil)
    default:
      return false
    }
    return true
  }

  /// A push said that the call is over, in case Dart didn't hear it. Not one
  /// that was picked up here: the push is about that, too.
  func stopped(_ id: String) {
    guard let id = UUID(uuidString: id), !answered.contains(id) else { return }
    over(id, .remoteEnded)
  }

  // MARK: The system's screen

  /// [done]: false when the system can't ring.
  private func report(_ id: UUID, chat: String, name: String, video: Bool, done: @escaping (Bool) -> Void) {
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: name)
    update.localizedCallerName = name
    update.hasVideo = video
    update.supportsHolding = false
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    if shown[id] != nil {
      provider.reportCall(with: id, updated: update)
      return done(true)
    }
    if past.contains(id) { return done(true) }
    shown[id] = chat
    manualSound(true)
    provider.reportNewIncomingCall(with: id, update: update) { error in
      DispatchQueue.main.async {
        guard let error else { return done(true) }
        self.forget(id)
        // Silent, or from someone blocked: the app must not ring either.
        let code = (error as? CXErrorCodeIncomingCallError)?.code
        done(code == .filteredByDoNotDisturb || code == .filteredByBlockList)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) {
      if !self.answered.contains(id) { self.over(id, .unanswered) }
    }
  }

  private func over(_ id: UUID, _ why: CXCallEndedReason) {
    past.insert(id)
    guard shown[id] != nil else { return }
    provider.reportCall(with: id, endedAt: nil, reason: why)
    forget(id)
  }

  private func forget(_ id: UUID) {
    let talked = answered.remove(id) != nil
    shown[id] = nil
    guard shown.isEmpty else { return }
    muted = false
    // Else once the system has let go of the sound.
    if !talked { manualSound(false) }
  }

  private func tell(_ id: UUID, answer: Bool = false, declined: Bool = false) {
    guard let chat = shown[id] else { return }
    waiting = ["id": id.uuidString.lowercased(), "chat": chat, "account": accounts[id] ?? "", "answer": answer, "locked": false, "declined": declined]
    channel?.invokeMethod("opened", arguments: nil)
  }

  /// iOS gives an app without a screen only seconds. Enough to reach the chat
  /// server, and to say that the call was declined.
  private func stayAwake() {
    var task = UIBackgroundTaskIdentifier.invalid
    let end = {
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
    task = UIApplication.shared.beginBackgroundTask(withName: "A call", expirationHandler: end)
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: end)
  }

  // MARK: Pushes

  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    Push.shared.rings(credentials.token.map { String(format: "%02x", $0) }.joined())
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    Push.shared.rings("")
  }

  func pushRegistry(
    _ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    let about = payload.dictionaryPayload
    let chat = about["session"] as? String ?? ""
    let account = about["account"] as? String ?? ""
    let shared = about["shared"] as? Bool ?? false
    let name = (about["title"] as? String ?? chat) + (shared && !account.isEmpty ? " · \(account)" : "")
    // The id of the message says which call: see client.dart.
    let known = (about["id"] as? String).flatMap { $0.hasPrefix("call-") ? UUID(uuidString: String($0.dropFirst(5))) : nil }
    guard let id = known, !past.contains(id) else {
      // Nothing to ring for, but it has to be shown.
      let id = UUID()
      let update = CXCallUpdate()
      update.localizedCallerName = name
      provider.reportNewIncomingCall(with: id, update: update) { _ in completion() }
      provider.reportCall(with: id, endedAt: nil, reason: .remoteEnded)
      return
    }
    stayAwake()
    let new = shown[id] == nil
    accounts[id] = account
    report(id, chat: chat, name: name, video: false) { _ in completion() }
    if new { tell(id) }
  }

  // MARK: What the user does there

  func providerDidReset(_ provider: CXProvider) {
    for id in shown.keys {
      past.insert(id)
      forget(id)
    }
    channel?.invokeMethod("hangUp", arguments: nil)
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard shown[action.callUUID] != nil else { return action.fail() }
    // As WebRTC wants it. The system turns it on, louder than an app could.
    let session = RTCAudioSession.sharedInstance()
    session.lockForConfiguration()
    try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .allowBluetoothA2DP])
    session.unlockForConfiguration()
    if answered.insert(action.callUUID).inserted {
      stayAwake()
      tell(action.callUUID, answer: true)
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    let id = action.callUUID
    if answered.contains(id) {
      channel?.invokeMethod("hangUp", arguments: nil)
    } else {
      stayAwake()
      tell(id, declined: true)
    }
    past.insert(id)
    forget(id)
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    if muted != action.isMuted {
      muted = action.isMuted
      channel?.invokeMethod("mute", arguments: muted)
    }
    action.fulfill()
  }

  // MARK: Sound

  /// While the system has a call it says when there may be sound: any that
  /// starts before stays silent.
  private func manualSound(_ on: Bool) {
    let session = RTCAudioSession.sharedInstance()
    if on == session.useManualAudio { return }
    session.useManualAudio = on
    session.isAudioEnabled = false
  }

  func provider(_ provider: CXProvider, didActivate audio: AVAudioSession) {
    let session = RTCAudioSession.sharedInstance()
    session.audioSessionDidActivate(audio)
    session.isAudioEnabled = true
  }

  func provider(_ provider: CXProvider, didDeactivate audio: AVAudioSession) {
    let session = RTCAudioSession.sharedInstance()
    session.audioSessionDidDeactivate(audio)
    session.isAudioEnabled = false
    if shown.isEmpty { manualSound(false) }
  }
}
