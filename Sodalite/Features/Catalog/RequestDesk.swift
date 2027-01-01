#if !os(macOS)
import SwiftUI

/// Puts the panel, the question before a request is taken back and the short word afterwards over
/// whatever page is on screen. That page stays as it is underneath, focus included.
@MainActor
enum RequestDesk {
    // MARK: - Asking

    static func ask(_ request: TitleRequest, _ dependencies: DependencyContainer) {
        guard let appState = dependencies.appState else { return }
        let theme = dependencies.appearancePreferences.resolvedTheme
        weak var shown: UIViewController?
        #if os(iOS)
        let place = PhoneSheetPlace()
        let close = {
            place.isUp = false
            shown?.dismiss(animated: true)
            shown = nil
        }
        #else
        let close = { shown?.dismiss(animated: true); shown = nil }
        #endif
        let send = {
            Task {
                let draft = request.draft
                if await request.send() {
                    #if os(iOS)
                    // Only now that Seerr has said yes.
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    #endif
                    close()
                    say(request.state == .waiting ? "request.sent.waiting" : "request.sent")
                } else if shown == nil, let error = draft.error {
                    say(verbatim: error)
                }
            }
        }
        let manages = appState.activeSeerrUser?.canManageRequests == true
        #if os(tvOS)
        let panel = RequestPanel(
            request: request, managesRequests: manages, onSend: { _ = send() }, onClose: { close() })
        #else
        let panel = PhoneRequestSheet(
            request: request, managesRequests: manages, place: place, onSend: { _ = send() }, onClose: { close() })
        #endif
        let host = UIHostingController(rootView: panel
            .environment(\.appState, appState)
            .environment(\.dependencies, dependencies)
            .environment(\.appearanceTheme, theme)
            .preferredColorScheme(.dark)
            .tint(theme.palette.control.color))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        shown = host
        present(host)
    }

    // MARK: - Taking back

    /// What the button of a title that was asked for leads to.
    static func offer(_ request: TitleRequest, _ dependencies: DependencyContainer) {
        let person = dependencies.appState?.activeSeerrUser
        let more = request.hasMissingSeasons && person?.canRequest(request.title.key.type) == true
        if !more, !request.removable.isEmpty { return confirmRemoval(request) }
        let alert = UIAlertController(
            title: request.state.title,
            message: !more && request.removable.isEmpty ? String(localized: "request.notYours") : nil,
            preferredStyle: .alert)
        if more {
            alert.addAction(UIAlertAction(title: String(localized: "request.moreSeasons"), style: .default) { _ in
                ask(request, dependencies)
            })
        }
        if !request.removable.isEmpty {
            alert.addAction(UIAlertAction(title: String(localized: "request.remove"), style: .destructive) { _ in
                remove(request)
            })
        }
        let closes = more || !request.removable.isEmpty
        alert.addAction(UIAlertAction(title: String(localized: closes ? "common.cancel" : "common.ok"), style: .cancel))
        present(alert)
    }

    static func confirmRemoval(_ request: TitleRequest) {
        let alert = UIAlertController(
            title: String(localized: "request.remove.question"), message: String(localized: "request.remove.message"),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "request.remove"), style: .destructive) { _ in
            remove(request)
        })
        alert.addAction(UIAlertAction(title: String(localized: "common.cancel"), style: .cancel))
        present(alert)
    }

    private static func remove(_ request: TitleRequest) {
        Task {
            // From a hold menu Seerr has not been asked yet which request it is.
            await request.load()
            if let error = request.loadError { return say(verbatim: error) }
            guard !request.removable.isEmpty else { return say("request.notYours") }
            if await request.remove() { say("request.removed") } else if let error = request.actionError { say(verbatim: error) }
        }
    }

    // MARK: - On screen

    /// A hold menu is still closing when its action runs, and nothing can be put over it until it is gone.
    static func present(_ controller: UIViewController) {
        Task {
            for _ in 0..<40 {
                if let top = topController, !top.isBeingDismissed, !top.isBeingPresented {
                    return top.present(controller, animated: true)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.compactMap(\.keyWindow).first
    }

    private static var topController: UIViewController? {
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    private static weak var note: UIView?

    private static func say(_ key: String.LocalizationValue) { say(verbatim: String(localized: key)) }

    /// A line at the foot of the screen for a moment, on Apple TV on the side where no page has buttons. It never takes the focus.
    static func say(verbatim text: String) {
        guard let window else { return }
        note?.removeFromSuperview()
        let host = UIHostingController(rootView: RequestNote(text: text)), view = host.view!
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        #if os(tvOS)
        let size = host.sizeThatFits(in: CGSize(width: window.bounds.width - 320, height: 200))
        view.frame = CGRect(
            x: window.bounds.width - size.width - 80, y: window.bounds.height - size.height - 70,
            width: size.width, height: size.height)
        #else
        // In the middle, above the bar, and clear of one at the side. Wide open, in the right half: no words on the fold.
        var room = window.bounds.inset(by: window.safeAreaInsets)
        if PhoneMetrics.shape(of: window.bounds.size) == .openWide {
            let fold = window.bounds.midX + 16
            room = CGRect(x: fold, y: room.minY, width: room.maxX - fold, height: room.height)
        }
        let size = host.sizeThatFits(in: CGSize(width: room.width - 40, height: 200))
        view.frame = CGRect(
            x: room.midX - size.width / 2, y: room.maxY - size.height - (window.safeAreaInsets.right > 40 ? 24 : 84),
            width: size.width, height: size.height)
        #endif
        view.alpha = 0
        window.addSubview(view)
        note = view
        UIAccessibility.post(notification: .announcement, argument: text)
        UIView.animate(withDuration: 0.25) { view.alpha = 1 }
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            UIView.animate(withDuration: 0.35) { view.alpha = 0 } completion: { _ in view.removeFromSuperview() }
        }
    }
}

private struct RequestNote: View {
    let text: String

    var body: some View {
        #if os(tvOS)
        Text(verbatim: text)
            .font(AppType.button)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 36)
            .padding(.vertical, 20)
            .background { Capsule().fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.93)) }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(stops: PlayerBarMetrics.rim, startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
        #else
        Text(verbatim: text)
            .phoneText(.control)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 13)
            .background { RoundedRectangle(cornerRadius: 24).fill(Color(red: 0.1, green: 0.1, blue: 0.13).opacity(0.96)) }
            .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
        #endif
    }
}
#endif
