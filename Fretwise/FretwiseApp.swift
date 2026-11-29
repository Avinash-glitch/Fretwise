import SwiftUI

@main
struct FretwiseApp: App {
    @StateObject private var audio = AudioInput()
    @StateObject private var tunings = TuningStore()
    @StateObject private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(audio)
                .environmentObject(tunings)
                .environmentObject(router)
        }
    }
}

/// Which tab is showing, and a chord another screen wants the Chords tab to open.
final class AppRouter: ObservableObject {
    enum Tab: Hashable { case tuner, retune, drums, chords, camera }

    @Published var tab: Tab = .tuner
    @Published var pendingChordQuery: String?

    func openChord(_ query: String) {
        pendingChordQuery = query
        tab = .chords
    }
}

struct RootView: View {
    @EnvironmentObject private var audio: AudioInput
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $router.tab) {
            TunerView()
                .tabItem { Label("Tuner", systemImage: "tuningfork") }
                .tag(AppRouter.Tab.tuner)
            RetuneView(onStartTuning: { router.tab = .tuner })
                .tabItem { Label("Retune", systemImage: "arrow.up.arrow.down") }
                .tag(AppRouter.Tab.retune)
            DrumView()
                .tabItem { Label("Drums", systemImage: "circle.circle") }
                .tag(AppRouter.Tab.drums)
            ChordView()
                .tabItem { Label("Chords", systemImage: "music.note.list") }
                .tag(AppRouter.Tab.chords)
            CameraChordView()
                .tabItem { Label("Camera", systemImage: "camera.viewfinder") }
                .tag(AppRouter.Tab.camera)
        }
        .onAppear { updateMicrophone() }
        .onChange(of: router.tab) { updateMicrophone() }
        .onChange(of: scenePhase) { updateMicrophone() }
    }

    /// The mic only runs on the screens that listen, and only while the app is open.
    private func updateMicrophone() {
        let listens = router.tab == .tuner || router.tab == .retune || router.tab == .drums
        if listens && scenePhase == .active {
            audio.start()
        } else {
            audio.stop()
        }
    }
}

/// Shown when microphone access has been turned off.
struct MicrophoneDeniedBanner: View {
    var body: some View {
        VStack(spacing: 8) {
            Label("Microphone access is off", systemImage: "mic.slash")
                .font(.headline)
            Text("The tuner needs the microphone to hear your instrument.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
    }
}
