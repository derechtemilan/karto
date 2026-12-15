import Foundation

/// Lernzeit, gemeinsam für alle Stapel. Was schon verbraucht ist, bleibt beim Verlassen und beim Beenden stehen.
struct StudyTime: Codable, Equatable {
    /// Minuten, 0 ohne Grenze.
    var limit = 0
    /// Verbrauchte Sekunden.
    var spent: TimeInterval = 0
    /// Lerntag, an dem sie angefangen wurde. Am nächsten Tag beginnt sie von vorn.
    var day = Date.distantPast

    var left: Int { max(0, limit * 60 - Int(spent)) }
    var isUp: Bool { limit > 0 && spent >= Double(limit * 60) }
    /// true, wenn sie angefangen und noch nicht um ist.
    var started: Bool { limit > 0 && spent >= 1 && !isUp }
    var clock: String { String(format: "%d:%02d", left / 60, left % 60) }
}

extension Library {
    private var studyTimeFile: URL { root.appending(path: "lernzeit.json") }

    func loadStudyTime() {
        guard let data = try? Data(contentsOf: studyTimeFile), let saved = try? JSONDecoder().decode(StudyTime.self, from: data) else { return }
        studyTime = saved
        renewStudyTime()
    }
    func saveStudyTime() { try? JSONEncoder().encode(studyTime).write(to: studyTimeFile, options: .atomic) }
    /// Beginnt eine neue Lernzeit, 0 nimmt sie weg.
    func setStudyTime(_ minutes: Int) { studyTime = StudyTime(limit: minutes, day: studyDay); saveStudyTime() }
    /// Abgelaufene und gestrige Zeit fängt von vorn an, angefangene läuft weiter.
    func renewStudyTime() { if studyTime.isUp || (studyTime.spent > 0 && studyTime.day != studyDay) { setStudyTime(studyTime.limit) } }
}
