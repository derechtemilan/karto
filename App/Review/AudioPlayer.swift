import AnkiCore
import AVFoundation

/// Spielt Audiodateien und Sprachausgabe einer Karte nacheinander ab.
@MainActor
final class AudioPlayer: NSObject, AVSpeechSynthesizerDelegate {
    private var queue: [Anki_CardRendering_AVTag] = []
    private var media = URL(filePath: "/")
    private var player: AVPlayer?
    private var observer: NSObjectProtocol?
    private let speech = AVSpeechSynthesizer()
    /// true, bis alle Töne durch sind.
    private(set) var playing = false

    override init() { super.init(); speech.delegate = self }

    func play(_ tags: [Anki_CardRendering_AVTag], media: URL) {
        stop()
        queue = tags; self.media = media; playing = !tags.isEmpty
        next()
    }
    func stop() {
        queue = []; playing = false
        player?.pause(); player = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        speech.stopSpeaking(at: .immediate)
    }

    private func next() {
        guard !queue.isEmpty else { playing = false; return }
        switch queue.removeFirst().value {
        case .soundOrVideo(let file):
            let url = media.appending(path: (file as NSString).lastPathComponent)
            guard FileManager.default.fileExists(atPath: url.path) else { return next() }
            let item = AVPlayerItem(url: url)
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.next() }
            }
            player = AVPlayer(playerItem: item)
            player?.play()
        case .tts(let tag):
            let utterance = AVSpeechUtterance(string: tag.fieldText.plain)
            utterance.voice = AVSpeechSynthesisVoice(language: tag.lang.replacingOccurrences(of: "_", with: "-"))
            if tag.speed > 0 { utterance.rate = min(1, AVSpeechUtteranceDefaultSpeechRate * tag.speed) }
            speech.speak(utterance)
        case nil: next()
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.next() }
    }
}
