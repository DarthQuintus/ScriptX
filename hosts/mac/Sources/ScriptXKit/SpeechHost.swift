import AppKit
import AVFoundation
import Foundation
import Speech

/// sys.speak und sys.dictate.
final class SpeechHost: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    typealias Done = @Sendable (Result<Any?, Error>) -> Void

    // Alles nur auf dem Haupt-Thread.
    private var synth: AVSpeechSynthesizer?
    private var waiting: [ObjectIdentifier: Done] = [:]
    private var dictation: DictationPanel?

    func speak(_ text: String, done: @escaping Done) {
        DispatchQueue.main.async {
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { done(.success(nil)); return }
            let s = self.synth ?? AVSpeechSynthesizer()
            self.synth = s
            s.delegate = self
            let u = AVSpeechUtterance(string: text)
            u.voice = AVSpeechSynthesisVoice(language: Locale.preferredLanguages.first) ?? AVSpeechSynthesisVoice(language: nil)
            self.waiting[ObjectIdentifier(u)] = done
            s.speak(u)
        }
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { finished(ObjectIdentifier(u)) }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { finished(ObjectIdentifier(u)) }

    private func finished(_ id: ObjectIdentifier) {
        DispatchQueue.main.async { self.waiting.removeValue(forKey: id)?(.success(nil)) }
    }

    /// Ende des Laufs: Vorlesen abbrechen, Diktat schließen.
    func cancel() {
        DispatchQueue.main.async {
            self.synth?.stopSpeaking(at: .immediate)
            for done in self.waiting.values { done(.success(nil)) }
            self.waiting.removeAll()
            MainActor.assumeIsolated { self.dictation?.finish(nil) }
        }
    }

    func dictate(locale: String?, done: @escaping Done) {
        let start: @Sendable () -> Void = {
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let l = locale.map(Locale.init(identifier:)) ?? Locale(identifier: Locale.preferredLanguages.first ?? "de-DE")
                    guard self.dictation == nil, let r = SFSpeechRecognizer(locale: l), r.isAvailable else {
                        done(.failure(WireError("host_error", "Für „\(l.identifier)“ gibt es gerade keine Spracherkennung.")))
                        return
                    }
                    let panel = DictationPanel(recognizer: r) { text in
                        self.dictation = nil
                        done(.success(["text": wire(text)]))
                    }
                    do {
                        try panel.start()
                        self.dictation = panel
                    } catch {
                        done(.failure(WireError("host_error", "Das Mikrofon ließ sich nicht starten: \(error.localizedDescription)")))
                    }
                }
            }
        }
        SFSpeechRecognizer.requestAuthorization { @Sendable status in
            guard status == .authorized else { done(.failure(MacSystemServices.denied("die Spracherkennung", "Spracherkennung"))); return }
            AVCaptureDevice.requestAccess(for: .audio) { @Sendable ok in
                if ok { start() } else { done(.failure(MacSystemServices.denied("das Mikrofon", "Mikrofon"))) }
            }
        }
    }
}

/// Fenster, das mitschreibt: „Fertig“ liefert den Text, „Abbrechen“ oder Schließen nil.
@MainActor
private final class DictationPanel: NSObject, NSWindowDelegate {
    private let recognizer: SFSpeechRecognizer
    private let onEnd: (String?) -> Void
    private let engine = AVAudioEngine()
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?
    private let text = NSTextField(wrappingLabelWithString: "")
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 240), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private var ended = false

    init(recognizer: SFSpeechRecognizer, onEnd: @escaping (String?) -> Void) {
        self.recognizer = recognizer
        self.onEnd = onEnd
        super.init()
        window.title = "Diktat"
        window.isReleasedWhenClosed = false
        window.delegate = self
        text.stringValue = "Sprich jetzt …"
        text.font = .systemFont(ofSize: 16)
        let ok = NSButton(title: "Fertig", target: self, action: #selector(accept))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "Abbrechen", target: self, action: #selector(abort))
        cancel.keyEquivalent = "\u{1b}"
        let buttons = NSStackView(views: [cancel, ok])
        let content = NSView()
        for v in [text, buttons] {
            v.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(v)
        }
        NSLayoutConstraint.activate([
            text.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            text.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            text.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            text.bottomAnchor.constraint(lessThanOrEqualTo: buttons.topAnchor, constant: -12),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
        window.contentView = content
    }

    func start() throws {
        request.shouldReportPartialResults = true
        // Wenn möglich, bleibt die Aufnahme auf diesem Mac.
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw WireError("host_error", "kein Mikrofon gefunden") }
        let req = UncheckedBox(value: request)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in req.value.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); throw error }
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, _ in
            guard let s = result?.bestTranscription.formattedString, !s.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(s) } }
        }
        window.center()
        MacUIHost.bringToFront()
        window.makeKeyAndOrderFront(nil)
    }

    private var spoken = ""
    private func show(_ s: String) {
        guard !ended else { return }
        spoken = s
        text.stringValue = s
    }

    @objc private func accept() { finish(spoken) }
    @objc private func abort() { finish(nil) }
    func windowWillClose(_ notification: Notification) { finish(nil) }

    func finish(_ result: String?) {
        guard !ended else { return }
        ended = true
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
        task?.cancel()
        window.delegate = nil
        window.close()
        onEnd(result)
    }
}
