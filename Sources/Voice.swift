import AVFoundation
import Speech
import SwiftUI

struct DictationInsertion {
    struct Edit {
        let range: NSRange
        let text: String
    }

    private var current: String
    private var range: NSRange
    private let phrases: DictationPhrases
    private var lastSpeech = ""
    private var editedSpeech = ""
    private var inserted = false

    init(text: String, selection: NSRange, phrases: DictationPhrases = DictationPhrases()) {
        current = text
        range = selection
        self.phrases = phrases
    }

    mutating func update(_ speech: String, text: String, selection: NSRange) -> Edit? {
        // Speech updates leave the caret after the current insertion.
        // Moving it or selecting text starts a new insertion at that position.
        let expectedSelection = inserted ? NSRange(location:NSMaxRange(range),length:0) : range
        if selection != expectedSelection || !text.utf16.elementsEqual(current.utf16) {
            current = text
            range = selection
            editedSpeech = lastSpeech
            inserted = false
        }
        guard speech != lastSpeech else { return nil }
        lastSpeech = speech
        let pending: String
        if editedSpeech.isEmpty {
            pending = speech
        } else if let editedEnd = speech.range(of:editedSpeech,options:.anchored)?.upperBound {
            pending = String(speech[editedEnd...])
        } else {
            // After moving the insertion point, accept only newly dictated words.
            let previousWords = editedSpeech.split(whereSeparator:\.isWhitespace).count
            pending = speech.split(whereSeparator:\.isWhitespace).dropFirst(previousWords).joined(separator:" ")
        }
        // The dictionary rewrites only the fragment this insertion owns; typed text keeps its own wording.
        let phrase = phrases.apply(to:pending.trimmingCharacters(in:.whitespacesAndNewlines))
        guard !phrase.isEmpty || inserted, let target = Range(range,in:text) else { return nil }

        let before = text[..<target.lowerBound]
        let after = text[target.upperBound...]
        func space(between left: Character?, and right: Character?) -> String {
            guard let left, let right, !left.isWhitespace, !right.isWhitespace,
                  !"([{«„".contains(left), !".,!?:;…)]}»".contains(right) else { return "" }
            return " "
        }
        let replacement = space(between:before.last,and:phrase.first) + phrase + space(between:phrase.last,and:after.first)
        let edit = Edit(range:range,text:replacement)
        current = text.replacingCharacters(in:target,with:replacement)
        range.length = replacement.utf16.count
        inserted = true
        return edit
    }
}

@MainActor
final class Voice: ObservableObject {
    enum Phase { case idle, preparing, listening, finishing }
    @Published private(set) var phase = Phase.idle
    @Published var issue: String?
    @Published private var afterDictation: (() -> Void)?
    var busy: Bool { phase != .idle }
    var sendPending: Bool { afterDictation != nil }
    let synthesizer = AVSpeechSynthesizer()
    private let prepareBackend: () async throws -> any DictationBackend
    private var backend: (any DictationBackend)?
    private var startup: Task<Void,Never>?
    private var timeout: Task<Void,Never>?
    private var token = UUID()

    init(prepareBackend: (() async throws -> any DictationBackend)? = nil) {
        self.prepareBackend = prepareBackend ?? Self.prepareDefaultBackend
    }

    func toggle(hints: [String] = [], receive: @escaping (String) -> Void) {
        switch phase {
        case .idle: start(hints:hints,receive:receive)
        case .preparing: stop()
        case .listening: finish()
        case .finishing: break
        }
    }

    func finishForSend(_ send: @escaping () -> Void) {
        guard !sendPending else { return }
        switch phase {
        case .idle:
            if issue != nil { issue = nil }
            send()
        case .preparing:
            stop()
            send()
        case .listening, .finishing:
            afterDictation = send
            if phase == .listening { finish() }
        }
    }

    static func microphoneAllowed(status: AVAuthorizationStatus, request: () async -> Bool) async -> Bool {
        switch status {
        case .authorized: return true
        case .notDetermined: return await request()
        default: return false
        }
    }

    private static func prepareDefaultBackend() async throws -> any DictationBackend {
        guard await microphoneAllowed(status:AVCaptureDevice.authorizationStatus(for:.audio), request:{ await AVCaptureDevice.requestAccess(for:.audio) }) else {
            throw BuroError(L("Разреши AI - Command Center использовать микрофон в системных настройках."))
        }
        try Task.checkCancellation()
        let locale = LanguageManager.shared.language.speechLocale
        if #available(macOS 26, *), let language = await DictationTranscriber.supportedLocale(equivalentTo:locale) {
            return ContinuousDictation(locale:language)
        }
        return try LegacyDictation()
    }

    private func start(hints: [String], receive: @escaping (String) -> Void) {
        issue = nil
        phase = .preparing
        let session = token
        startup = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                let backend = try await self.prepareBackend()
                try Task.checkCancellation()
                self.backend = backend
                try await backend.start(hints:hints,receive:{ [weak self] speech in
                    if self?.token == session { receive(speech) }
                },ended:{ [weak self] error in
                    if self?.token == session { self?.ended(error) }
                })
                if self.token == session { self.phase = .listening; self.startup = nil }
            } catch {
                if self.token == session { self.ended(error) }
            }
        }
    }

    private func finish() {
        phase = .finishing
        timeout = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(8)) }
            catch { return }
            self?.ended(BuroError(L("Диктовка завершилась с задержкой. Распознанный текст сохранён.")))
        }
        backend?.finish()
    }

    private func ended(_ error: Error?) {
        let send = afterDictation
        stop()
        if let error { issue = error.localizedDescription }
        else { send?() }
    }

    func stop() {
        token = UUID()
        startup?.cancel()
        timeout?.cancel()
        startup = nil
        timeout = nil
        afterDictation = nil
        backend?.cancel()
        backend = nil
        if issue != nil { issue = nil }
        if phase != .idle { phase = .idle }
    }

    func read(_ text: String) {
        stop()
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at:.immediate); return }
        let utterance = AVSpeechUtterance(string:text)
        utterance.voice = AVSpeechSynthesisVoice(language:LanguageManager.shared.language.speechIdentifier)
        synthesizer.speak(utterance)
    }
}

struct Dictate: View {
    @ObservedObject var voice: Voice
    let editor: MessageEditor.Handle

    var body: some View {
        Button {
            if voice.busy {
                voice.toggle { _ in }
            } else {
                // One snapshot of the dictionary serves both the recognizer hints and the inserted words.
                let phrases = DictationDictionary.shared.snapshot()
                if let receive = editor.input?.dictationReceiver(phrases:phrases) {
                    voice.toggle(hints:phrases.hints,receive:receive)
                }
            }
        } label: {
            switch voice.phase {
            case .idle: Label(L("Диктовать"),systemImage:"mic")
            case .preparing: Label(L("Подключение…"),systemImage:"mic")
            case .listening: Label(L("Закончить"),systemImage:"stop.circle.fill")
            case .finishing: Label(L("Распознаю…"),systemImage:"ellipsis")
            }
        }.disabled(voice.phase == .finishing)
            .help(L("Можно делать паузы. Нажми «Закончить», когда текст готов."))
            .onDisappear { voice.stop() }
    }
}
