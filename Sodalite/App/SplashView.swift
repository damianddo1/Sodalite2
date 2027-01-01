import SwiftUI

/// Brand splash shown while AppRouter restores the session. Logo fades + grows 80%→100% over appearDuration, holds, fades out; minimum on-screen time is SplashView.minimumDisplayDuration (1.2s, enforced in AppRouter) so it never blinks past on a fast restore.
struct SplashView: View {

    @Environment(\.appState) private var appState

    private let appearDuration: Double = 0.6

    @State private var hasAppeared = false

    var body: some View {
        ZStack {
            ground
                .ignoresSafeArea()

            VStack(spacing: 16) {
                mark
                    .frame(width: PhoneLayout.isOn ? nil : 280, height: PhoneLayout.isOn ? nil : 280)
                    .scaleEffect(hasAppeared ? 1.0 : 0.8)
                    .opacity(hasAppeared ? 1.0 : 0.0)

                if appState.isCloudSyncProbing {
                    HStack(spacing: 8) {
                        // One sign of loading per screen: on Apple TV the logo above is it.
                        #if !os(tvOS)
                        if !PhoneLayout.isOn {
                            ProgressView()
                                .tint(.white)
                        }
                        #endif
                        Text("cloudSync.launch.loading", bundle: .main)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: PhoneLayout.isOn ? .infinity : nil, maxHeight: PhoneLayout.isOn ? .infinity : nil)
            // In the middle of the whole screen, also where a folding phone keeps its clock at the side.
            .ignoresSafeArea(edges: PhoneLayout.isOn ? .all : [])
        }
        .onAppear {
            withAnimation(.easeOut(duration: appearDuration)) {
                hasAppeared = true
            }
        }
    }

    @ViewBuilder
    private var mark: some View {
        #if os(tvOS)
        NexusLoader(.splash)
        #else
        if PhoneLayout.isOn {
            NexusLoader(.splash)
        } else {
            Image("Logo")
                .resizable()
                .aspectRatio(contentMode: .fit)
        }
        #endif
    }

    @ViewBuilder
    private var ground: some View {
        if PhoneLayout.isOn {
            RadialGradient(
                stops: [
                    .init(color: Color(red: 0.165, green: 0.102, blue: 0.071), location: 0),
                    .init(color: Color(red: 0.067, green: 0.067, blue: 0.078), location: 0.62),
                    .init(color: Color(red: 0.043, green: 0.043, blue: 0.055), location: 1),
                ], center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: 620)
        } else {
            Color.black
        }
    }

    static let minimumDisplayDuration: Double = 1.2
}
