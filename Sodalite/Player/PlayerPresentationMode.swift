import Foundation

/// How a `PlayerHostController` relates to the view model it shows. One view model can move between
/// the normal player, a multiview grid and a tile's full screen without reloading or stopping (Sodalite#175).
enum PlayerPresentationMode: Sendable, Equatable {
    /// A fresh player: loads on appear, stops on dismiss.
    case standalone
    /// The survivor of a multiview session: already playing, otherwise a normal player.
    case continuing
    /// A tile's full screen: the multiview session owns playback and app lifecycle.
    case multiviewTile

    var launchesPlayback: Bool { self == .standalone }
    var stopsOnDismiss: Bool { self != .multiviewTile }
    var observesAppLifecycle: Bool { self != .multiviewTile }
    var offersPictureInPicture: Bool { self != .multiviewTile }
    /// iPhone titles use the app's own window for the button and for leaving the app. iPad and live TV
    /// keep AVKit's, which only starts on leaving; the two must never both be armed.
    func usesOwnPictureInPicture(isPhone: Bool, isLive: Bool) -> Bool {
        offersPictureInPicture && isPhone && !isLive
    }
    var offersMultiview: Bool { self != .multiviewTile }
    /// The Multiview chip stays in a tile's full screen and goes back to the grid, like Back.
    var returnsToMultiview: Bool { self == .multiviewTile }
}
