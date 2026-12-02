import AVFoundation
import CoreMedia
import Speech

struct DictationTranscript {
    private struct Phrase {
        let range: CMTimeRange
        let text: String
        let final: Bool
    }
    private var phrases: [Phrase] = []

    mutating func update(_ text: String, in range: CMTimeRange, final: Bool) -> String {
        phrases.removeAll { !$0.final && !$0.range.intersection(range).isEmpty }
        if !text.isEmpty {
            let phrase = Phrase(range:range,text:text,final:final)
            let index = phrases.lastIndex { $0.range.start <= range.start }.map { $0 + 1 } ?? 0
            phrases.insert(phrase,at:index)
        }
        return phrases.reduce("") { Self.join($0,$1.text) }
    }

    static func join(_ draft: String,_ speech: String) -> String {
        let phrase = speech.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let first = phrase.first else { return draft }
        guard let last = draft.last else { return phrase }
        return draft + (last.isWhitespace || ".,!?:;…)]»".contains(first) ? "" : " ") + phrase
    }
}

@MainActor
protocol DictationBackend: AnyObject {
    func start(hints: [String], receive: @escaping (String)->Void, ended: @escaping (Error?)->Void) async throws
    func finish()
    func cancel()
}

@available(macOS 26, *)
@MainActor
final class ContinuousDictation: DictationBackend {
    private let transcriber: DictationTranscriber
    private let analyzer: SpeechAnalyzer
    private let audio = AVAudioEngine()
    private var tapInstalled = false
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void,Never>?
    private var finalization: Task<Void,Never>?

    init(locale: Locale) {
        let transcriber = DictationTranscriber(locale:locale,preset:.progressiveLongDictation)
        self.transcriber = transcriber
        analyzer = SpeechAnalyzer(modules:[transcriber])
    }

    func start(hints: [String], receive: @escaping (String)->Void, ended: @escaping (Error?)->Void) async throws {
        if let install = try await AssetInventory.assetInstallationRequest(supporting:[transcriber]) {
            try await install.downloadAndInstall()
        }
        try Task.checkCancellation()
        let input = audio.inputNode
        let source = input.outputFormat(forBus:0)
        guard source.channelCount > 0, source.sampleRate > 0,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:[transcriber],considering:source),
              let converter = AVAudioConverter(from:source,to:format) else {
            throw BuroError(L("Не удалось подключить входной микрофон. Проверь настройки звука macOS."))
        }
        if !hints.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = hints
            try await analyzer.setContext(context)
        }
        let (stream,continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.continuation = continuation
        try await analyzer.start(inputSequence:stream)
        try Task.checkCancellation()
        results = Task { [transcriber] in
            var transcript = DictationTranscript()
            do {
                for try await result in transcriber.results {
                    try Task.checkCancellation()
                    receive(transcript.update(String(result.text.characters),in:result.range,final:result.isFinal))
                }
                if !Task.isCancelled { ended(nil) }
            } catch {
                if !Task.isCancelled { ended(error) }
            }
        }
        input.installTap(onBus:0,bufferSize:2048,format:source) { buffer,_ in
            if let converted = DictationAudio.convert(buffer,using:converter) {
                continuation.yield(AnalyzerInput(buffer:converted))
            }
        }
        tapInstalled = true
        do { try audio.start() }
        catch { cancel(); throw error }
    }

    private func stopInput() {
        audio.stop()
        if tapInstalled { audio.inputNode.removeTap(onBus:0); tapInstalled = false }
        continuation?.finish()
        continuation = nil
    }

    func finish() {
        stopInput()
        finalization = Task { [analyzer] in
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            catch { await analyzer.cancelAndFinishNow() }
        }
    }

    func cancel() {
        stopInput()
        results?.cancel()
        finalization?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

enum DictationAudio {
    // The tap reuses its capture buffer. Give the analyzer its own converted buffer.
    static func convert(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let format = converter.outputFormat
        let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength)*format.sampleRate/buffer.format.sampleRate)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to:output,error:&error) { _,flag in
            flag.pointee = supplied ? .noDataNow : .haveData
            defer { supplied = true }
            return supplied ? nil : buffer
        }
        return status != .error && output.frameLength > 0 ? output : nil
    }
}
