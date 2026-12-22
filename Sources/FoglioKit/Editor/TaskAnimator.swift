import AppKit

/// Avanzamento delle micro-animazioni dell'editor, per attività. Non tocca mai il testo:
/// se un'animazione si interrompe, lo stato finale è comunque corretto.
@MainActor
final class TaskAnimator {
    enum Channel { case check, visibility, appear }

    private struct Track {
        var start: CFTimeInterval, duration: Double, from: CGFloat, to: CGFloat
        func value(_ now: CFTimeInterval) -> CGFloat {
            let t = min(max((now - start) / duration, 0), 1)
            let eased = 1 - pow(1 - t, 3)
            return from + (to - from) * CGFloat(eased)
        }
    }

    private struct Key: Hashable { var id: UUID; var channel: Channel }
    private var tracks: [Key: Track] = [:]
    private var link: CADisplayLink?
    private weak var view: NSView?
    /// Riceve gli elementi la cui altezza è cambiata.
    var onFrame: ((Set<UUID>) -> Void)?

    init(view: NSView) { self.view = view }

    var enabled: Bool {
        view?.window?.isVisible == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func value(_ id: UUID, _ channel: Channel) -> CGFloat? {
        tracks[Key(id: id, channel: channel)]?.value(CACurrentMediaTime())
    }

    func run(_ id: UUID, _ channel: Channel, from: CGFloat, to: CGFloat, duration: Double, delay: Double = 0) {
        guard enabled else { return }
        let start = value(id, channel) ?? from
        tracks[Key(id: id, channel: channel)] = Track(start: CACurrentMediaTime() + delay, duration: duration, from: start, to: to)
        if link == nil {
            link = view?.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
    }

    func cancel(_ id: UUID, _ channel: Channel) { tracks[Key(id: id, channel: channel)] = nil }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let resized = Set(tracks.filter { $0.key.channel == .visibility && $0.value.start <= now }.map(\.key.id))
        tracks = tracks.filter { now < $0.value.start + $0.value.duration }
        if tracks.isEmpty { stop() }
        onFrame?(resized)
    }

    func stop() {
        link?.invalidate()
        link = nil
        tracks = [:]
    }
}
