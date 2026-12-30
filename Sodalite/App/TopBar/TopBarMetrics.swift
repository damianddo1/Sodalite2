import SwiftUI

/// The tvOS top bar Sodalite draws itself. Its place on screen is the system bar's, measured in the
/// tvOS 26 simulator with XCUITest (2026-10-21): the bar's frame at y=46, 68pt tall, and a tab's
/// root content starting at y=157. Keeping those numbers is what lets every page keep the layout it
/// was built against.
///
/// The system bar did not fit: its glass pill is capped at 1252pt, and six German tabs need about
/// 1310, so the last one was cut off (project_tabbar_truncation_accepted). Here every
/// tab carries its title for as long as they fit beside the clock (`widestCapsule`); past that only
/// the selected one does and the others show their icon.
enum TopBarMetrics {
    static let barTop: CGFloat = 46
    static let barHeight: CGFloat = 68
    /// Where a tab's root content began under the system bar.
    static let contentTop: CGFloat = 157
    /// tvOS's own title-safe margin at the top, which the content already sits below.
    static let systemSafeTop: CGFloat = 60
    /// What the bar adds to the safe area of a tab's root page.
    static var contentInset: CGFloat { contentTop - systemSafeTop }

    /// How far the bar has to travel to be fully off screen, for a page that hides it.
    static var travel: CGFloat { barTop + barHeight }

    static let panelPadding: CGFloat = 6
    static let itemSpacing: CGFloat = 4
    static let itemHorizontalPadding: CGFloat = 20
    static var itemHeight: CGFloat { barHeight - panelPadding * 2 }
    static let avatarDiameter: CGFloat = 48
    static let labelSpacing: CGFloat = 11
    /// The clock and the profile picture end where the rows' own margin does.
    static let cornerInset: CGFloat = 50
    /// The widest the centred capsule may be and still clear them.
    static let widestCapsule: CGFloat = 1240
    /// How long the droplet has to stand on a tab before its page comes. Quick clicks pass it.
    static let pageRest: Duration = .milliseconds(150)
    /// The leaving page is gone before the arriving one shows. While both are half seen the graphics chip
    /// draws two whole screens apart from everything else, 17 to 31 ms a frame on the Apple TV against 10
    /// to 14 for one.
    static let pageFadeOut = Animation.easeOut(duration: 0.08)
    static let pageFadeIn = Animation.easeOut(duration: 0.15).delay(0.08)
}
