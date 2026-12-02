import AVFoundation
import Speech

@MainActor
final class LegacyDictation: DictationBackend {
    private let audio = AVAudioEngine()
    private let recognizer: SFSpeechRecognizer
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapInstalled = false
    private var finishing = false
    private var generation = UUID()
    private var hints: [String] = []
    private var committed = ""
    private var preview = ""
    private var lastWordEnd: TimeInterval = 0

    init() throws {
        guard let speech = SFSpeechRecognizer(locale:LanguageManager.shared.language.speechLocale), speech.isAvailable else {
            throw BuroError(L("Диктовка на выбранном языке сейчас недоступна в macOS."))
        }
        recognizer = speech
    }

    func start(hints: [String], receive: @escaping (String)->Void, ended: @escaping (Error?)->Void) async throws {
        self.hints = hints
        var permission = SFSpeechRecognizer.authorizationStatus()
        if permission == .notDetermined {
            permission = await withCheckedContinuation { callback in
                SFSpeechRecognizer.requestAuthorization { callback.resume(returning:$0) }
            }
        }
        try Task.checkCancellation()
        guard permission == .authorized else {
            throw BuroError(L("Разреши распознавание речи для AI - Command Center в системных настройках."))
        }
        try startPhrase(receive:receive,ended:ended)
    }

    private func startPhrase(receive: @escaping (String)->Void, ended: @escaping (Error?)->Void) throws {
        let input = audio.inputNode
        let format = input.outputFormat(forBus:0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            throw BuroError(L("Выбери входной микрофон в настройках звука macOS."))
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        // Every request after a pause needs the hints again.
        request.contextualStrings = hints
        self.request = request
        generation = UUID()
        let current = generation
        task = recognizer.recognitionTask(with:request) { [weak self] result,error in
            Task { @MainActor in
                guard let self, self.generation == current else { return }
                if let speech = result?.bestTranscription, !speech.formattedString.isEmpty {
                    if let first = speech.segments.first, self.lastWordEnd > 0, first.timestamp > self.lastWordEnd + 0.2 {
                        self.committed = DictationTranscript.join(self.committed,self.preview)
                    }
                    self.preview = speech.formattedString
                    if let last = speech.segments.last { self.lastWordEnd = last.timestamp + last.duration }
                    receive(DictationTranscript.join(self.committed,self.preview))
                }
                if let error { ended(error) }
                else if result?.isFinal == true {
                    if self.finishing { ended(nil); return }
                    self.committed = DictationTranscript.join(self.committed,self.preview)
                    self.preview = ""
                    self.lastWordEnd = 0
                    self.stopInput()
                    do { try self.startPhrase(receive:receive,ended:ended) }
                    catch { ended(error) }
                }
            }
        }
        input.installTap(onBus:0,bufferSize:1024,format:format) { buffer,_ in request.append(buffer) }
        tapInstalled = true
        audio.prepare()
        try audio.start()
    }

    private func stopInput() {
        audio.stop()
        if tapInstalled { audio.inputNode.removeTap(onBus:0); tapInstalled = false }
        request?.endAudio()
    }

    func finish() {
        finishing = true
        stopInput()
        task?.finish()
    }

    func cancel() {
        generation = UUID()
        stopInput()
        task?.cancel()
        task = nil
        request = nil
    }
}
