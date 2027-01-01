import AetherEngine
import Foundation
import Testing
@testable import Sodalite

@Suite("PiP session machine")
struct PiPSessionMachineTests {
    typealias M = PiPSessionMachine

    @Test("begin activates an idle session")
    func beginActivates() {
        #expect(M.transition(.idle, .begin) == (.active, .none))
    }

    @Test("restore request re-presents and enters restoring")
    func restoreRepresents() {
        #expect(M.transition(.active, .restoreRequested) == (.restoring, .represent))
    }

    @Test("didStop after restore keeps playback, releases ownership")
    func didStopAfterRestore() {
        #expect(M.transition(.restoring, .didStop) == (.idle, .continueFullscreen))
    }

    @Test("didStop without restore closes the session")
    func didStopClosesSession() {
        #expect(M.transition(.active, .didStop) == (.idle, .closeSession))
    }

    @Test("preempt stops PiP and closes, from active and restoring")
    func preemptStopsAndCloses() {
        #expect(M.transition(.active, .preempt) == (.idle, .stopPiPAndClose))
        #expect(M.transition(.restoring, .preempt) == (.idle, .stopPiPAndClose))
    }

    @Test("preempt with no session is a no-op")
    func preemptIdleNoOp() {
        #expect(M.transition(.idle, .preempt) == (.idle, .none))
    }

    @Test("player dismissed after restore releases refs without stopping playback")
    func playerDismissedReleases() {
        #expect(M.transition(.idle, .playerDismissed) == (.idle, .releaseRefs))
        #expect(M.transition(.active, .playerDismissed) == (.idle, .releaseRefs))
    }

    @Test("stray events while idle are no-ops")
    func strayEventsIdle() {
        #expect(M.transition(.idle, .restoreRequested) == (.idle, .none))
        #expect(M.transition(.idle, .didStop) == (.idle, .none))
    }

    // MARK: iPhone, window started by leaving the app

    @Test("coming back puts the picture into the page that stayed up")
    func returnToApp() {
        #expect(M.transition(.idle, .beginInline) == (.inline, .none))
        #expect(M.transition(.inline, .returnedToApp) == (.returning, .stopWindow))
        // Stopping from code asks for a restore too, and AVKit waits for the answer.
        #expect(M.transition(.returning, .restoreRequested) == (.returning, .answerRestore))
        #expect(M.transition(.returning, .didStop) == (.idle, .continueFullscreen))
    }

    @Test("the window's full screen button returns to the same page, and coming active stops nothing twice")
    func fullScreenButtonFromOutside() {
        #expect(M.transition(.inline, .restoreRequested) == (.returning, .answerRestore))
        #expect(M.transition(.returning, .returnedToApp) == (.returning, .none))
    }

    @Test("a window the button started stays a window")
    func buttonWindowStays() {
        #expect(M.transition(.active, .returnedToApp) == (.active, .none))
        #expect(M.transition(.idle, .returnedToApp) == (.idle, .none))
    }

    @Test("closing or replacing the window closes the page behind it")
    func inlineCloses() {
        #expect(M.transition(.inline, .didStop) == (.idle, .closePage))
        #expect(M.transition(.inline, .preempt) == (.idle, .stopPiPAndClosePage))
        #expect(M.transition(.returning, .preempt) == (.idle, .stopPiPAndClosePage))
    }

    @Test("a window that never opened leaves a player on screen")
    func startFailed() {
        #expect(M.transition(.active, .startFailed) == (.idle, .reopenPlayer))
        #expect(M.transition(.inline, .startFailed) == (.idle, .continueFullscreen))
        #expect(M.transition(.idle, .startFailed) == (.idle, .none))
    }
}

@Suite("Play while a window is up")
struct PiPPlayRequestTests {
    private func decide(_ id: String, source: String? = nil, fromStart: Bool = false, queue: Bool = false,
                        window: String? = "a", windowSource: String? = "a1") -> PiPPlayRequest {
        .decide(requestedItemID: id, requestedSourceID: source, startFromBeginning: fromStart, isQueue: queue,
                windowItemID: window, windowSourceID: windowSource)
    }

    @Test func sameTitleComesBack() {
        #expect(decide("a") == .bringBack(fromStart: false))
        #expect(decide("a", source: "a1") == .bringBack(fromStart: false))
        #expect(decide("a", fromStart: true) == .bringBack(fromStart: true))
        // The window has not learned its version yet.
        #expect(decide("a", source: "a1", windowSource: "") == .bringBack(fromStart: false))
    }

    @Test func anythingElseReplaces() {
        #expect(decide("b") == .replace)
        #expect(decide("a", source: "a2") == .replace)
        #expect(decide("a", queue: true) == .replace)
        #expect(decide("a", window: nil) == .replace)
    }
}

@Suite("Whose picture in picture window")
struct PiPOwnerTests {
    @Test func onlyIPhoneTitlesUseTheOwnWindow() {
        let mode = PlayerPresentationMode.standalone
        #expect(mode.usesOwnPictureInPicture(isTouch: true, isLive: false))
        #expect(!mode.usesOwnPictureInPicture(isTouch: false, isLive: false))
        #expect(!mode.usesOwnPictureInPicture(isTouch: true, isLive: true))
        #expect(!PlayerPresentationMode.multiviewTile.usesOwnPictureInPicture(isTouch: true, isLive: false))
    }
}

@Suite("Lock screen on iPhone")
struct PiPRemoteCommandTests {
    @Test func skipsAndDragsStayInsideTheTitle() {
        #expect(PiPRemoteCommand.skip(10).seekTarget(position: 50, duration: 100) == 60)
        #expect(PiPRemoteCommand.skip(-10).seekTarget(position: 4, duration: 100) == 0)
        #expect(PiPRemoteCommand.skip(10).seekTarget(position: 95, duration: 100) == 100)
        // No length known yet.
        #expect(PiPRemoteCommand.skip(10).seekTarget(position: 95, duration: 0) == 105)
        #expect(PiPRemoteCommand.move(to: 30).seekTarget(position: 80, duration: 100) == 30)
        #expect(PiPRemoteCommand.move(to: .nan).seekTarget(position: 80, duration: 100) == nil)
    }

    @Test func playAndPauseMoveNothing() {
        #expect(PiPRemoteCommand.toggle.seekTarget(position: 20, duration: 90) == nil)
    }

    @Test func onlyAJumpIsPublishedAgain() {
        #expect(!PiPRemoteCommand.positionJumped(published: 10, rate: 1, secondsSince: 60, now: 70.4))
        #expect(!PiPRemoteCommand.positionJumped(published: 10, rate: 0, secondsSince: 60, now: 10))
        #expect(PiPRemoteCommand.positionJumped(published: 10, rate: 1, secondsSince: 5, now: 25))
        #expect(PiPRemoteCommand.positionJumped(published: 40, rate: 1, secondsSince: 5, now: 35))
    }
}

/// A video in the small window belongs to the profile that opened it. It must not play on for the next one,
/// who may not even be allowed to open it.
@Suite("Small window and a profile switch", .serialized)
@MainActor
struct PiPProfileSwitchTests {
    private let server = JellyfinServer(
        id: "srv-pip", name: "Home", internalURL: URL(string: "http://10.0.0.3:8096"), externalURL: nil)

    private func container() throws -> DependencyContainer {
        let container = DependencyContainer(keychainService: InMemoryKeychain(), httpClient: ProfileSwitchBoundaryTests.HookedHTTPClient())
        let parent = try JSONDecoder().decode(
            JellyfinUser.self, from: Data(#"{"Id":"user-a","Name":"Parent","ServerId":"srv-pip"}"#.utf8))
        try container.saveSession(server: server, user: parent, token: "token-a", password: nil)
        return container
    }

    private func openWindow() throws -> (PlayerHostController, PlayerViewModel) {
        let item = try JSONDecoder().decode(JellyfinItem.self, from: Data(#"{"Id":"m1","Name":"Film","Type":"Movie"}"#.utf8))
        let vm = PlayerViewModel(
            item: item, startFromBeginning: true, playbackService: RecordingPlaybackService(), userID: "user-a",
            preferences: PlaybackPreferences(store: UserDefaults(suiteName: "test.pipswitch.\(UUID())")!),
            engine: try AetherEngine(), sharedOutputRole: .primary)
        let host = PlayerHostController(viewModel: vm, theme: .default, mode: .standalone, onDismiss: {})
        PiPSessionCoordinator.shared.beginSession(player: host, viewModel: vm)
        return (host, vm)
    }

    @Test("switching to another profile closes the window")
    func switchCloses() throws {
        let container = try container()
        let window = try openWindow()
        #expect(PiPSessionCoordinator.shared.hasActiveSession)

        try container.switchToUser(
            RememberedUser(id: "user-b", serverID: server.id, name: "Kid", imageTag: nil, token: "token-b"), server: server)

        #expect(!PiPSessionCoordinator.shared.hasActiveSession)
        withExtendedLifetime(window) {}
    }

    @Test("signing out closes it as well, and the same profile again leaves it alone")
    func sameProfileKeeps() throws {
        let container = try container()
        let window = try openWindow()

        try container.switchToUser(
            RememberedUser(id: "user-a", serverID: server.id, name: "Parent", imageTag: nil, token: "token-a"), server: server)
        #expect(PiPSessionCoordinator.shared.hasActiveSession)

        try container.clearSession()
        #expect(!PiPSessionCoordinator.shared.hasActiveSession)
        withExtendedLifetime(window) {}
    }
}

/// The tests run on Apple TV, where these lines do not exist, so they are read instead.
@Suite("Volume indicator and the small window")
struct PiPVolumeIndicatorTests {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Every play in the window used to hide the system's indicator, with no page of ours to show one.
    @Test("playing takes the indicator over only while the player's page watches the volume")
    func onlyWithPage() throws {
        let lines = try source("Sodalite/Player/PlayerViewModel.swift").components(separatedBy: "\n")
            .filter { $0.contains("PlayerSystemVolume.activate()") }
        #expect(lines.count == 1)
        #expect(lines.allSatisfy { $0.contains("if self.volumeObservation != nil") })
    }

    @Test("closing the window gives it back")
    func givenBack() throws {
        let host = try source("Sodalite/Player/PlayerHostController.swift")
        let start = try #require(host.range(of: "func letGoAfterPiP() {"))
        let end = try #require(host.range(of: "\n    }\n", range: start.upperBound..<host.endIndex))
        #expect(host[start.upperBound..<end.lowerBound].contains("viewModel.stopVolumeObservation()"))
    }
}
