import UIKit

struct TrackOption: Identifiable, Hashable {
    let id: String
    let name: String
    let selected: Bool
}

enum EngineEvent {
    case playing, paused, buffering
    case time(Double, duration: Double)
    case ended
    case failed(String)
    case pictureInPicture(Bool)
    /// The system asked to bring the player interface back.
    case restore
}

@MainActor
protocol PlayerEngine: AnyObject {
    var view: UIView { get }
    var onEvent: ((EngineEvent) -> Void)? { get set }
    var videoSize: CGSize { get }
    var audioTracks: [TrackOption] { get }
    var textTracks: [TrackOption] { get }
    var canPictureInPicture: Bool { get }
    func load(_ url: URL, startAt: Double, live: Bool)
    func play()
    func pause()
    func seek(to seconds: Double)
    func setRate(_ rate: Float)
    /// 0 to 1, on top of the device volume.
    func setVolume(_ volume: Float)
    func selectAudio(_ id: String)
    func selectText(_ id: String?)
    func startPictureInPicture()
    func stopPictureInPicture()
    func stop()
}
