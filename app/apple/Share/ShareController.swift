// The share extension: Dispatch in the share menu of other apps. It puts what
// is shared where the app finds it, and opens the app to ask which chat it is
// for. Both Xcode projects compile this file.
#if os(iOS)
  import UIKit
  typealias Screen = UIViewController
#else
  import Cocoa
  typealias Screen = NSViewController
#endif

@objc(ShareController)
final class ShareController: Screen {
  private static let most = 20
  private var began = false

  #if os(iOS)
    private let label = UILabel()

    override func viewDidLoad() {
      super.viewDidLoad()
      view.backgroundColor = .systemBackground
      label.numberOfLines = 0
      label.textAlignment = .center
      show()
    }

    // Only now is there a way to the app that opens links.
    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      begin()
    }

    private func say(_ text: String) { label.text = text }

    private func open(_ link: URL, done: @escaping (Bool) -> Void) {
      var next: UIResponder? = self
      while let here = next {
        if let app = here as? UIApplication { return app.open(link, options: [:], completionHandler: done) }
        next = here.next
      }
      done(false)
    }
  #else
    private let label = NSTextField(wrappingLabelWithString: "")

    override func loadView() {
      view = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 120))
      label.alignment = .center
      show()
    }

    override func viewDidAppear() {
      super.viewDidAppear()
      begin()
    }

    private func say(_ text: String) { label.stringValue = text }

    private func open(_ link: URL, done: (Bool) -> Void) { done(NSWorkspace.shared.open(link)) }
  #endif

  private func show() {
    say("One moment…")
    label.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
    ])
  }

  private func begin() {
    guard !began else { return }
    began = true
    let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
    let given = Array(items.flatMap { $0.attachments ?? [] }.prefix(Self.most))
    guard let folder = Handover.begin() else { return end("This can't be shared: there is no room for it.") }
    var texts = [String?](repeating: nil, count: given.count)
    var copied = false
    let all = DispatchGroup()
    for (i, one) in given.enumerated() {
      let own = folder.appendingPathComponent(String(format: "%02d", i))
      let done = { (text: String?, file: URL?) in
        DispatchQueue.main.async {
          texts[i] = text
          copied = copied || file != nil
          all.leave()
        }
      }
      all.enter()
      if let type = one.file {
        one.copy(type, into: own) { done(nil, $0) }
      } else if one.canLoadObject(ofClass: URL.self) {
        _ = one.loadObject(ofClass: URL.self) { url, _ in
          // The Finder's files come as links to them.
          guard let url, url.isFileURL else { return done(url?.absoluteString, nil) }
          done(nil, NSItemProvider.copy(url, into: own))
        }
      } else if one.canLoadObject(ofClass: String.self) {
        _ = one.loadObject(ofClass: String.self) { text, _ in done(text, nil) }
      } else {
        done(nil, nil)
      }
    }
    all.notify(queue: .main) { [self] in
      var text = texts.compactMap { $0 }.joined(separator: "\n")
      // With a link this is the title of its page.
      if text.isEmpty, !copied { text = items.compactMap { $0.attributedContentText?.string }.joined(separator: "\n") }
      guard copied || !text.isEmpty else {
        try? FileManager.default.removeItem(at: folder)
        return end("There is nothing in this that can go into a chat.")
      }
      if !text.isEmpty {
        try? text.write(to: folder.appendingPathComponent("text.txt"), atomically: true, encoding: .utf8)
      }
      guard Handover.ready(folder) else { return end("This can't be shared.") }
      open(Handover.link) { [self] opened in
        opened ? close() : end("Ready. Open the app to choose the chat.")
      }
    }
  }

  /// Leaves the time to read it.
  private func end(_ text: String) {
    say(text)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in close() }
  }

  private func close() { extensionContext?.completeRequest(returningItems: nil, completionHandler: nil) }
}
