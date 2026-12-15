import AVFoundation
import Speech
import SwiftUI

/// Gesprochenes als laufender Text. Was der Erkenner abgeschlossen hat, bleibt stehen, der Rest darf sich noch ändern.
struct Transcript {
    private var done: [String] = []
    private var current = ""
    var text: String { (done + [current]).filter { !$0.isEmpty }.joined(separator: " ") }

    mutating func take(_ text: String, ended: Bool) {
        // Nach einer Pause fängt der Erkenner manchmal ohne Ankündigung von vorn an.
        if !current.isEmpty, text.count < current.count / 2 { done.append(current) }
        current = text
        if ended { done.append(current); current = "" }
    }
}

/// Diktieren in das Eingabefeld des Agenten.
@MainActor @Observable
final class Dictation {
    enum Event { case level(Float), text(String, ended: Bool), finished(String?) }
    /// Läuft, bis `stop` gerufen wird. Danach kommt noch der letzte Text und `finished`.
    protocol Source: AnyObject {
        func start(words: [String], _ emit: @escaping @Sendable (Event) -> Void) async throws
        func stop()
    }
    static var makeSource: () -> any Source = { Microphone() }

    private(set) var listening = false
    /// Lautstärke der letzten Augenblicke, 0 bis 1.
    private(set) var levels = Dictation.silence
    private static let silence = [Float](repeating: 0, count: 14)

    @ObservationIgnored private var source: (any Source)?
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private var before = ""
    @ObservationIgnored private var written = ""

    /// Schreibt fortlaufend hinter den Text, der schon im Feld steht.
    func start(_ draft: String, words: [String], write: @escaping (String) -> Void, failed: @escaping (String) -> Void) {
        guard !listening else { return }
        run += 1
        let id = run, source = Self.makeSource()
        self.source = source; listening = true; levels = Self.silence; transcript = Transcript(); before = draft; written = draft
        Task {
            do {
                try await source.start(words: words) { event in Task { @MainActor [weak self] in self?.handle(event, id, write, failed) } }
                if run != id || !listening { source.stop() }
            } catch {
                guard run == id else { return }
                cancel(); failed(error.localizedDescription)
            }
        }
    }

    /// Hört auf zuzuhören. Der letzte Satz wird noch fertig erkannt.
    func finish() { guard listening else { return }; listening = false; source?.stop() }
    /// Beendet alles sofort, es kommt kein Text mehr nach.
    func cancel() { run += 1; listening = false; source?.stop(); source = nil }
    /// Wer ins Feld tippt, hat Vorrang.
    func edited(_ draft: String) { if source != nil, draft != written { cancel() } }

    private func handle(_ event: Event, _ id: Int, _ write: (String) -> Void, _ failed: (String) -> Void) {
        guard id == run else { return }
        switch event {
        case .level(let level): if listening { levels = levels.dropFirst() + [level] }
        case .text(let text, let ended):
            transcript.take(text, ended: ended)
            let gap = before.isEmpty || before.last!.isWhitespace || transcript.text.isEmpty ? "" : " "
            written = before + gap + transcript.text
            write(written)
        case .finished(let problem):
            cancel()
            if let problem { failed(problem) }
        }
    }
}

/// Mikrofon und Apples Spracherkennung. Auf dem Gerät, wenn die Sprache dafür geladen ist.
private final class Microphone: Dictation.Source, @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    func start(words: [String], _ emit: @escaping @Sendable (Dictation.Event) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Problem.microphone }
        guard await Self.allowed() else { throw Problem.recognition }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: Locale.preferredLanguages.first ?? "de-DE")) ?? SFSpeechRecognizer(), recognizer.isAvailable else { throw Problem.unavailable }
        self.recognizer = recognizer
        request.shouldReportPartialResults = true; request.addsPunctuation = true; request.taskHint = .dictation
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.contextualStrings = words

        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Problem.missing }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [request] buffer, _ in
            request.append(buffer); emit(.level(Self.level(buffer)))
        }
        task = recognizer.recognitionTask(with: request) { result, error in
            if let result { emit(.text(result.bestTranscription.formattedString, ended: result.isFinal || result.speechRecognitionMetadata != nil)) }
            guard error != nil || result?.isFinal == true else { return }
            // Stille ist kein Fehler.
            let quiet = (error as NSError?).map { $0.domain == "kAFAssistantErrorDomain" && [203, 216, 1110].contains($0.code) || $0.domain == "kLSRErrorDomain" && $0.code == 301 } ?? true
            emit(.finished(quiet ? nil : error?.localizedDescription))
        }
        engine.prepare()
        do { try engine.start() } catch { input.removeTap(onBus: 0); task?.cancel(); throw Problem.missing }
    }

    func stop() {
        if engine.isRunning { engine.stop(); engine.inputNode.removeTap(onBus: 0) }
        request.endAudio()
    }

    private static func allowed() async -> Bool {
        await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) } }
    }
    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
        // −50 dB ist Stille, −12 dB normales Sprechen.
        return min(1, max(0, (10 * log10(sum / Float(buffer.frameLength) + 1e-9) + 50) / 38))
    }

    enum Problem: LocalizedError {
        case microphone, recognition, unavailable, missing
        var errorDescription: String? {
            switch self {
            case .microphone: L("Karto darf das Mikrofon nicht benutzen. Erlauben kannst du es in den Systemeinstellungen unter Datenschutz & Sicherheit, Mikrofon.")
            case .recognition: L("Karto darf die Spracherkennung nicht benutzen. Erlauben kannst du es in den Systemeinstellungen unter Datenschutz & Sicherheit, Spracherkennung.")
            case .unavailable: L("Die Spracherkennung ist gerade nicht verfügbar.")
            case .missing: L("Es ist kein Mikrofon angeschlossen.")
            }
        }
    }
}

/// Ausschlag der Stimme als schmale Balken.
struct Waveform: View {
    let levels: [Float]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { Capsule().frame(width: 2, height: 3 + 15 * CGFloat(levels[$0])) }
        }
        .frame(height: 20).foregroundStyle(Theme.ink).animation(.linear(duration: 0.08), value: levels).accessibilityHidden(true)
    }
}
