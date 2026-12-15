import AVFoundation

/// Spielt Audiodateien und Sprachausgabe einer Karte nacheinander ab.
@MainActor
final class AudioPlayer: NSObject, AVSpeechSynthesizerDelegate {
    private var queue: [RenderedCard.Sound] = []
    private var media = URL(filePath: "/")
    private var player: AVPlayer?
    private var observer: NSObjectProtocol?
    private let speech = AVSpeechSynthesizer()
    /// true, bis alle Töne durch sind.
    private(set) var playing = false

    override init() { super.init(); speech.delegate = self }

    func play(_ tags: [RenderedCard.Sound], media: URL) {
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
        switch queue.removeFirst() {
        case .file(let file):
            let url = media.appending(path: (file as NSString).lastPathComponent)
            guard FileManager.default.fileExists(atPath: url.path) else { return next() }
            let item = AVPlayerItem(url: url)
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.next() }
            }
            player = AVPlayer(playerItem: item)
            player?.play()
        case .speech(let text, let language, let speed):
            let utterance = AVSpeechUtterance(string: text.plain)
            utterance.voice = AVSpeechSynthesisVoice(language: language.replacingOccurrences(of: "_", with: "-"))
            if speed > 0 { utterance.rate = min(1, AVSpeechUtteranceDefaultSpeechRate * speed) }
            speech.speak(utterance)
        }
    }
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.next() }
    }
}
