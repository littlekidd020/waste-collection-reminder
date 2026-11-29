import AVFoundation
import LensCore
import SwiftData
import SwiftUI
import UIKit

/// The Sort tab: point the camera at a thing and it names the bin under the household's rules.
/// Without a camera, permission or a usable recogniser it offers the list, which gives the same verdicts.
struct SortView: View {
    /// True while the Sort tab is the selected tab.
    let isActive: Bool
    /// Set by a reminder that used to open the Guide: open the list.
    @Binding var listRequested: Bool

    @Query private var profiles: [UserProfile]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var model: SortModel?
    @State private var source: (any SortFrameSource)?
    @State private var showList = false
    @State private var builtFor: LensHousehold?
    @State private var buildSerial = 0

    private var profile: UserProfile? { profiles.first }
    private var household: LensHousehold { SortHousehold.make(profile: profile) }
    private var council: Council? { profile.flatMap { DataService.shared.council(for: $0) } }

    /// The camera runs only while the tab is on screen, the app is active, permission is granted
    /// and nothing covers the viewfinder.
    private var shouldRun: Bool {
        guard let model, source != nil else { return false }
        return model.isLive && isActive && scenePhase == .active && !showList
    }

    var body: some View {
        Group {
            if let model {
                if model.isLive, let source {
                    SortViewfinder(model: model, source: source, councilName: council?.name, openList: { showList = true })
                        .environment(\.colorScheme, .dark)
                } else {
                    SortWelcomeView(phase: model.phase,
                                    turnOn: { Task { await model.requestCamera() } },
                                    openSettings: openSettings,
                                    openList: { showList = true })
                }
            } else {
                SortLoadingView()
            }
        }
        .toolbarColorScheme(model?.isLive == true ? .dark : nil, for: .tabBar)
        .task(id: shouldRun) {
            guard shouldRun, let source, let model else { return }
            for await frame in source.frames() {
                await model.receive(frame)
            }
        }
        .onChange(of: model?.phase == .looking, initial: true) { _, hunting in
            // convert no frames while a reading is held; only hunting reads them
            source?.setPaused(!hunting)
        }
        .onChange(of: source == nil) { _, _ in source?.setPaused(model?.phase != .looking) }
        // An interrupted or failed camera is stopped and can't recover by itself: coming back to
        // the tab or the app tries it again.
        .onChange(of: isActive) { _, active in if active { model?.retryCamera() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active, isActive { model?.retryCamera() } }
        .onAppear(perform: build)
        .onChange(of: household) { _, _ in build() }
        .onChange(of: listRequested, initial: true) { _, requested in
            if requested { showList = true; listRequested = false }
        }
        #if DEBUG
        .onAppear { if LensDebug.openList { showList = true } }
        #endif
        .sheet(isPresented: $showList) {
            SortListView(household: household, council: council, log: SortLogStore.shared)
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    /// Builds the model and the source for this household, once, and again when the household changes.
    /// The recogniser is loaded off the main actor (the first load takes seconds); until then the tab
    /// shows "Getting ready…". Only the latest build installs its model.
    private func build() {
        let household = household
        guard builtFor != household else { return }
        builtFor = household
        buildSerial += 1
        let serial = buildSerial
        Task { @MainActor in
            let made = await Self.make(for: household)
            guard serial == buildSerial, builtFor == household else { return }
            use(made.model, made.source)
        }
    }

    /// Makes the model and its frame source. Never loads the recogniser on the main actor.
    @MainActor
    private static func make(for household: LensHousehold) async -> (model: SortModel, source: (any SortFrameSource)?) {
        let engine = LensEngine.shared
        let log = SortLogStore.shared
        #if DEBUG
        if LensDebug.selfTest {
            Task.detached(priority: .utility) { LensDebug.printSelfTest(engine: engine, household: household) }
        }
        let forcedPhase: SortModel.Phase? = switch LensDebug.state {
        case "intro": .intro
        case "denied": .denied
        case "unavailable": .unavailable(.noCamera)
        default: nil
        }
        if let forcedPhase {
            let recognizer = await engine.prepareRecognizer()
            return (SortModel(household: household, recognizer: recognizer, segmenter: engine.makeSegmenter(), log: log, phase: forcedPhase), nil)
        }
        if let name = LensDebug.sample, let picture = LensSamplePicture.load(name) {
            let fixture = LensDebug.fixture.flatMap(engine.item(id:))
            let forced = LensDebug.state == "unsure" ? LensDebug.unsureFixtureIDs.compactMap(engine.item(id:)) : nil
            // a fixture or a forced state never asks the recogniser, so the stand-in is enough
            let recognizer: any LensRecognizing = (fixture != nil || forced != nil || LensDebug.state == "looking")
                ? LensFixtureRecognizer() : await engine.prepareRecognizer()
            let model = SortModel(household: household, recognizer: recognizer,
                                  segmenter: LensSampleSegmenter(cutout: LensDebug.noCutout ? nil : picture.cutout),
                                  log: log, phase: recognizer.isUsable ? .looking : .unavailable(.noRecognizer),
                                  fixture: fixture, forcedUnsure: forced)
            return (model, LensSampleSource(picture: picture))
        }
        #endif
        let recognizer = await engine.prepareRecognizer()
        let hasCamera = CameraFeed.isAvailable
        let model = SortModel(household: household, recognizer: recognizer, segmenter: engine.makeSegmenter(), log: log,
                              phase: SortModel.initialPhase(hasCamera: hasCamera, recognizerUsable: recognizer.isUsable,
                                                            authorization: AVCaptureDevice.authorizationStatus(for: .video)))
        return (model, hasCamera ? CameraFeed() : nil)
    }

    private func use(_ model: SortModel, _ source: (any SortFrameSource)?) {
        source?.onInterruption = { [weak model] started in model?.interrupted(started) }
        source?.onFailure = { [weak model] in model?.failed() }
        self.source = source
        self.model = model
    }
}

/// Shown while the recogniser loads on a first launch: the ground, a small spinner and one line.
struct SortLoadingView: View {
    var body: some View {
        ZStack {
            LinenGround()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(Palette.muted)
                Text(L("Getting ready…"))
                    .kerbFont(15, relativeTo: .subheadline)
                    .foregroundStyle(Palette.muted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(L("Getting ready…"))
            .accessibilityIdentifier("sortLoading")
        }
    }
}

/// The one log of sorted things, in Application Support. "Remove saved data" clears it.
@MainActor
enum SortLogStore {
    static let shared: LensLog = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return LensLog(directory: base.appendingPathComponent("SortLog", isDirectory: true))
    }()
}

// MARK: - Intro, denied, unavailable

/// What Sort does, on the linen: the glass ring as the hero, one title, two sentences, one primary
/// button and the list.
struct SortWelcomeView: View {
    let phase: SortModel.Phase
    let turnOn: () -> Void
    let openSettings: () -> Void
    let openList: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    private var sentences: [String] {
        switch phase {
        case .denied:
            return [L("Camera access is off for Bin Day NZ. Turn it on in Settings to sort with the camera."),
                    L("Pictures are read on this device and never leave it.")]
        case .unavailable(.interrupted):
            return [L("The camera is being used by something else. Sort will carry on when it is free."),
                    L("You can still find any thing in the list.")]
        case .unavailable(.failed):
            return [L("The camera stopped working. Leave this tab and come back to try again."),
                    L("You can still find any thing in the list.")]
        case .unavailable:
            return [L("This device can't sort with the camera."),
                    L("Find any thing in the list to see which bin it goes in under your council's rules.")]
        default:
            return [L("Point your camera at something you are throwing away. Bin Day names its bin under your council's rules."),
                    L("Pictures are read on this device and never leave it.")]
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36)
                    .padding(.bottom, 40)
                    .accessibilityHidden(true)
                Text(L("What bin?"))
                    .kerbFont(44, .bold, relativeTo: .largeTitle)
                    .foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(sentences, id: \.self) { sentence in
                        Text(sentence)
                            .kerbFont(17, relativeTo: .body)
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity)
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { LinenGround() }
        .safeAreaInset(edge: .bottom) { actions }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.85)) { shown = true }
        }
    }

    private var hero: some View {
        ZStack {
            // the ring's shadow on the linen, a ring itself so the middle stays clear
            Circle()
                .stroke(Palette.shadow.opacity(0.20), lineWidth: 14)
                .frame(width: 170, height: 170)
                .blur(radius: 9)
                .offset(x: 4, y: 12)
            Color.clear
                .frame(width: 184, height: 184)
                .glassEffect(.regular, in: Annulus(thickness: 16))
            Circle()
                .strokeBorder(Palette.line, lineWidth: 0.5)
                .frame(width: 152, height: 152)
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(Palette.accent)
        }
        .frame(height: 200)
    }

    private var actions: some View {
        VStack(spacing: 6) {
            switch phase {
            case .intro:
                primary(L("Turn on the camera"), action: turnOn)
                quiet(L("Find it in the list"), action: openList)
            case .denied:
                primary(L("Open Settings"), action: openSettings)
                quiet(L("Find it in the list"), action: openList)
            default:
                primary(L("Find it in the list"), action: openList)
            }
        }
        .frame(maxWidth: 600)
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            LinearGradient(colors: [Palette.ground.opacity(0), Palette.ground.opacity(0.92)],
                           startPoint: .top, endPoint: .init(x: 0.5, y: 0.35))
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { KerbPrimaryButtonLabel(title: title) }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
    }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .kerbFont(17, .semibold, relativeTo: .headline)
                .foregroundStyle(Palette.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ScaleButtonStyle())
    }
}
