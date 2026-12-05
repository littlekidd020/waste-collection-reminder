import LensCore
import SwiftUI
import UIKit

/// The camera states: the picture, the ring, the verdict over a scrim and the ports. Laid out on the
/// full screen, because the ring's square is what the recogniser reads.
struct SortViewfinder: View {
    let model: SortModel
    let source: any SortFrameSource
    let councilName: String?
    let openList: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var targets: [String: CGRect] = [:]
    @State private var flights: [SortFlight] = []
    @State private var sorting = false
    @State private var drag: CGSize = .zero
    @State private var dragging = false
    @State private var pulses: [String: Int] = [:]
    @State private var swallows = 0
    @State private var lifts = 0
    @State private var torch = false
    @State private var safari: GuideLink?
    @State private var showRules = false

    static let space = "sortViewfinder"
    static let portHeight: CGFloat = 52
    static let trayHeight: CGFloat = 48

    var body: some View {
        // The reader keeps the safe area, so its insets are real (status bar, tab bar); the layers below
        // are laid out on the full screen around it.
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let full = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                              height: geo.size.height + insets.top + insets.bottom)
            let ring = SortGeometry.ring(in: full, wide: sizeClass == .regular)
            let portsTop = full.height - insets.bottom - 10 - Self.portHeight
            let verdictTop = ring.maxY + 14
            let side: CGFloat = 24
            let width = min(full.width - side * 2, 560)
            ZStack(alignment: .topLeading) {
                picture(full)
                scrims(full, ring: ring, verdictTop: verdictTop, top: insets.top)
                SortRing(rect: ring, state: ringState, serial: model.lock?.serial ?? 0)
                outline(full)
                held(full, ring: ring)
                SortFlightsView(flights: flights)
                    .frame(width: full.width, height: full.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                viewfinderTarget(ring)
                if model.phase == .looking && !sorting {
                    hint(ring)
                }
                let trayTop = portsTop - 10 - Self.trayHeight
                verdictZone(top: verdictTop, bottom: (dropOff == nil ? portsTop - 14 : trayTop - 10), width: width, full: full)
                    .opacity(sorting ? 0.14 : 1)
                    .animation(.easeOut(duration: 0.16), value: sorting)
                if let dropOff {
                    SortTray(dropOff: dropOff, pulse: pulses["tray", default: 0], height: Self.trayHeight,
                             sort: { sort(velocity: .zero) }, openLink: { safari = GuideLink(url: $0) })
                        .frame(width: width)
                        .position(x: full.width / 2, y: trayTop + Self.trayHeight / 2)
                        .transition(.opacity)
                        .accessibilitySortPriority(1.5)
                }
                topBar(width: width)
                    .position(x: full.width / 2, y: insets.top + 6 + 22)
                SortPorts(ports: model.ports, lit: litStreams, pulses: pulses, available: width, height: Self.portHeight,
                          sort: { sort(velocity: .zero) })
                    .frame(width: width, height: Self.portHeight)
                    .position(x: full.width / 2, y: portsTop + Self.portHeight / 2)
            }
            .frame(width: full.width, height: full.height)
            .coordinateSpace(.named(Self.space))
            .position(x: full.width / 2 - insets.leading, y: full.height / 2 - insets.top)
            .onPreferenceChange(SortTargetKey.self) { targets = $0 }
            .onAppear { model.viewSize = full; model.ring = ring }
            .onChange(of: full) { _, size in
                model.viewSize = size
                model.ring = SortGeometry.ring(in: size, wide: sizeClass == .regular)
            }
        }
        .background(Lens.night.ignoresSafeArea())
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.6), trigger: model.holdCount)
        .sensoryFeedback(trigger: model.lock) { old, new in
            guard let new, new.serial != old?.serial || new.outcome != old?.outcome else { return nil }
            if new.verdict?.isNoBin == true { return .warning }
            return .selection
        }
        .sensoryFeedback(.impact(weight: .light), trigger: lifts)
        .sensoryFeedback(.impact(weight: .medium), trigger: swallows)
        .onChange(of: model.lock) { old, new in
            if let new, new.serial != old?.serial || new.outcome != old?.outcome { announce(new) }
            #if DEBUG
            if LensDebug.openRules, new?.verdict != nil, old == nil {
                Task { try? await Task.sleep(for: .seconds(1.2)); showRules = true }
            }
            #endif
        }
        .onChange(of: model.phase) { _, phase in
            if phase == .unsure {
                AccessibilityNotification.Announcement(unsureTitle).post()
            }
        }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
        .sheet(isPresented: $showRules) {
            if let lock = model.lock, let verdict = lock.verdict {
                SortRuleSheet(item: lock.item, parts: verdict.parts, answers: lock.answers)
                    .presentationDetents([.medium, .large])
                    .environment(\.colorScheme, .light)
            }
        }
    }

    // MARK: - The picture

    @ViewBuilder
    private func picture(_ full: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if let feed = source as? CameraFeed {
                CameraPreview(feed: feed)
                    .frame(width: full.width, height: full.height)
            } else if let still = source.still {
                SortFrameImage(image: still, view: full)
            }
            if let frozen = model.frozen {
                SortFrameImage(image: frozen, view: full)
            }
            // dimmed a little while a verdict is read over it
            Color.black.opacity(model.phase == .looking ? 0 : 0.16)
                .frame(width: full.width, height: full.height)
                .animation(.easeOut(duration: 0.3), value: model.phase)
        }
        .frame(width: full.width, height: full.height)
        .clipped()
        .accessibilityHidden(true)
    }

    /// Scrims that keep white text at 4.5:1 or better on anything, even a white bench: under the top
    /// bar, and from the verdict's first line down (black at 0.66 or more there).
    private func scrims(_ full: CGSize, ring: CGRect, verdictTop: CGFloat, top: CGFloat) -> some View {
        let h = max(full.height, 1)
        let start = max(0, (ring.midY + ring.height * 0.25) / h)
        let firstLine = min(1, verdictTop / h)
        return ZStack {
            LinearGradient(stops: [.init(color: Lens.night.opacity(0.62), location: 0),
                                   .init(color: Lens.night.opacity(0.50), location: (top + 50) / h),
                                   .init(color: Lens.night.opacity(0), location: (top + 120) / h)],
                           startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [.init(color: Lens.night.opacity(0), location: start),
                                   .init(color: Lens.night.opacity(0.68), location: firstLine),
                                   .init(color: Lens.night.opacity(0.80), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .frame(width: full.width, height: full.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - The ring and what it holds

    private var ringState: SortRing.State {
        if sorting { return .hunting }
        switch model.phase {
        case .locked:
            guard let lock = model.lock else { return .hunting }
            // a drawn outline carries the colour; the ring steps back to a thin neutral line
            if lock.cutout != nil, model.frozen != nil, !dragging { return .outlined }
            if let verdict = lock.verdict { return .locked(verdict.parts[0].destination.light) }
            return .locked(Lens.pale)
        case .unsure: return .locked(Lens.pale)
        default: return .hunting
        }
    }

    /// The cut-out's outline, drawn on in the bin's light once it arrives.
    @ViewBuilder
    private func outline(_ full: CGSize) -> some View {
        if !sorting, !dragging, let lock = model.lock, let cutout = lock.cutout, let frozen = model.frozen {
            let fill = SortGeometry.fill(view: full, buffer: CGSize(width: frozen.width, height: frozen.height))
            let parts = lock.verdict?.parts
            let lights: [Color] = cutout.outline.indices.map { index in
                guard let parts else { return Lens.pale }
                let part = cutout.outline.count == parts.count ? parts[index] : parts[0]
                return part.destination.light
            }
            SortOutline(loops: cutout.outline.map { $0.map(fill.view(fromUnit:)) }, lights: lights, serial: lock.serial)
                .frame(width: full.width, height: full.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The thing lifted under a finger: the cut-out, or the ring's contents when there is none.
    @ViewBuilder
    private func held(_ full: CGSize, ring: CGRect) -> some View {
        if dragging, let piece = liftedPiece(full, ring: ring) {
            SortPieceImage(piece: piece)
                .scaleEffect(1.06)
                .shadow(color: Lens.night.opacity(0.55), radius: 14, x: 4, y: 12)
                .position(x: piece.rect.midX + drag.width, y: piece.rect.midY + drag.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func liftedPiece(_ full: CGSize, ring: CGRect) -> SortPiece? {
        if let lock = model.lock, let cutout = lock.cutout, let frozen = model.frozen {
            let fill = SortGeometry.fill(view: full, buffer: CGSize(width: frozen.width, height: frozen.height))
            return SortPiece(image: cutout.image, rect: fill.view(fromUnit: cutout.box), round: false)
        }
        if let image = model.ringImage {
            return SortPiece(image: image, rect: ring.insetBy(dx: 12, dy: 12), round: true)
        }
        return nil
    }

    /// The ring as a control: tap to look now, flick the thing to its bin.
    private func viewfinderTarget(_ ring: CGRect) -> some View {
        Circle()
            .fill(Color.white.opacity(0.001))
            .frame(width: ring.width, height: ring.height)
            .contentShape(Circle())
            .position(x: ring.midX, y: ring.midY)
            .onTapGesture(perform: lookAgain)
            .gesture(flick(ring))
            .accessibilityElement()
            .accessibilityLabel(L("Viewfinder"))
            .accessibilityValue(model.lock.map { $0.item.name.current } ?? "")
            .accessibilityHint(L("Double tap to look now"))
            .accessibilityAddTraits(.isButton)
            .accessibilitySortPriority(1)
    }

    private func flick(_ ring: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.space))
            .onChanged { value in
                guard canSort, !sorting else { return }
                if !dragging { dragging = true; lifts += 1 }
                drag = value.translation
            }
            .onEnded { value in
                guard dragging else { return }
                let travel = hypot(value.predictedEndTranslation.width, value.predictedEndTranslation.height)
                if travel > 90 || hypot(value.translation.width, value.translation.height) > 70 {
                    sort(velocity: CGVector(dx: value.velocity.width, dy: value.velocity.height))
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { drag = .zero }
                    dragging = false
                }
            }
    }

    private func hint(_ ring: CGRect) -> some View {
        Text(L("Hold one thing in the ring."))
            .kerbFont(15, .semibold, relativeTo: .subheadline)
            .foregroundStyle(Lens.paper)
            .shadow(color: Lens.night.opacity(0.7), radius: 6, y: 1)
            .multilineTextAlignment(.center)
            .frame(width: max(ring.width, 240))
            .position(x: ring.midX, y: ring.maxY + 30)
            .transition(.opacity)
    }

    // MARK: - Top bar

    private func topBar(width: CGFloat) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Text(councilName ?? L("New Zealand rules"))
                    .kerbFont(15, .semibold, relativeTo: .subheadline)
                    .foregroundStyle(Lens.paper)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .glassEffect(.regular, in: Capsule())
                    .accessibilityLabel(L("Rules: %@", councilName ?? L("New Zealand rules")))
                Spacer(minLength: 0)
                GlassCircleButton(systemImage: "list.bullet", label: L("Find it in the list"), action: openList)
                if source.hasTorch {
                    GlassCircleButton(systemImage: torch ? "flashlight.on.fill" : "flashlight.off.fill",
                                      label: torch ? L("Turn the torch off") : L("Turn the torch on")) {
                        torch.toggle()
                        source.setTorch(torch)
                    }
                }
            }
        }
        .frame(width: width)
    }

    // MARK: - The verdict

    private var litStreams: [LensStream] {
        guard model.phase == .locked, let verdict = model.lock?.verdict else { return [] }
        return verdict.parts.compactMap(\.destination.stream)
    }

    private var canSort: Bool {
        guard model.phase == .locked, let verdict = model.lock?.verdict else { return false }
        return !verdict.parts.isEmpty
    }

    private var unsureTitle: String {
        model.correcting ? L("Which one is it?") : L("Not sure about this one.")
    }

    /// The drop-off of the first part no kerbside bin takes: the thing itself, or the lid of a split.
    private var dropOff: LensDropOff? {
        guard model.phase == .locked, let parts = model.lock?.verdict?.parts else { return nil }
        for part in parts { if case .noBin(let dropOff) = part.destination { return dropOff } }
        return nil
    }

    /// The verdict, at full width. When the full rule lines would not fit, one "See the rule" row stands in
    /// for them; when even that would not fit (very large text), the zone scrolls.
    private func verdictZone(top: CGFloat, bottom: CGFloat, width: CGFloat, full: CGSize) -> some View {
        let height = max(80, bottom - top)
        return ViewThatFits(in: .vertical) {
            content(compact: false)
            content(compact: true)
            ScrollView {
                content(compact: true)
                    .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            // the last line fades out instead of being cut
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: max(0, (height - 22) / height)),
                                       .init(color: .black.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        // a new identity per reading, so its lines arrive again (one id here: ViewThatFits needs its
        // candidates' ids to differ)
        .id(verdictKey)
        .frame(width: width, height: height, alignment: .topLeading)
        .position(x: full.width / 2, y: top + height / 2)
        .accessibilityElement(children: .contain)
        .accessibilitySortPriority(2)
    }

    private var verdictKey: String {
        switch model.phase {
        case .locked: model.lock.map { "\($0.serial)-\($0.answers.count)" } ?? "locked"
        case .unsure: "unsure-\(model.candidates.map(\.id).joined())"
        default: "none"
        }
    }

    private func content(compact: Bool) -> some View {
        SortVerdictContent(model: model, unsureTitle: unsureTitle, compactRule: compact,
                           openList: openList, notThis: notThis, lookAgain: lookAgain, openSource: { safari = GuideLink(url: $0) },
                           openRules: { showRules = true })
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Drop whatever is held and read the next frame now: the ring's tap and the "Look again" buttons.
    private func lookAgain() {
        guard !sorting else { return }
        withAnimation(.easeOut(duration: 0.2)) { model.lookNow() }
        source.lookNow()
    }

    private func notThis() {
        if !model.notThis() { openList() }
    }

    private func announce(_ lock: SortModel.Lock) {
        var words = [lock.item.name.current]
        switch lock.outcome {
        case .question(let question):
            words.append(question.text.current)
        case .verdict(let verdict):
            for (index, part) in verdict.parts.enumerated() {
                if index > 0 { words.append(part.name.current) }
                words.append(part.title(lock.item, answers: lock.answers))
                words.append(part.instruction.current)
            }
        }
        AccessibilityNotification.Announcement(words.joined(separator: ". ")).post()
    }

    // MARK: - Sorting

    /// Sends the thing to its port (or the tray), then logs it and looks again.
    private func sort(velocity: CGVector) {
        guard canSort, !sorting, let lock = model.lock, let verdict = lock.verdict else { return }
        let full = model.viewSize
        let ring = model.ring
        sorting = true
        let piece = liftedPiece(full, ring: ring)
        let offset = drag
        let wasDragging = dragging
        dragging = false
        drag = .zero
        if !wasDragging { lifts += 1 }

        func key(_ destination: LensDestination) -> String { destination.stream?.rawValue ?? "tray" }
        func target(_ destination: LensDestination) -> CGPoint {
            let rect = targets[key(destination)] ?? CGRect(x: full.width / 2, y: full.height - 120, width: 1, height: 1)
            return CGPoint(x: rect.midX, y: rect.midY - 6)
        }

        if reduceMotion {
            for (index, part) in verdict.parts.enumerated() {
                let k = key(part.destination)
                Task { try? await Task.sleep(for: .seconds(0.12 * Double(index))); pulses[k, default: 0] += 1; swallows += 1 }
            }
            let settle = 0.35 + 0.12 * Double(verdict.parts.count)
            Task {
                try? await Task.sleep(for: .seconds(settle))
                withAnimation(.easeOut(duration: 0.2)) { model.sorted() }
                sorting = false
            }
            return
        }

        let now = Date()
        var flights: [SortFlight] = []
        let from = (piece?.rect ?? ring.insetBy(dx: 40, dy: 40)).offsetBy(dx: offset.width, dy: offset.height)
        if let first = verdict.parts.first {
            flights.append(SortFlight(id: 0, start: now, piece: piece.map { SortPiece(image: $0.image, rect: from, round: $0.round) },
                                      from: from, to: target(first.destination), velocity: velocity,
                                      light: first.destination.light, core: first.destination.core, key: key(first.destination)))
        }
        for (index, part) in verdict.parts.dropFirst().enumerated() {
            let size: CGFloat = 22
            let token = CGRect(x: from.midX - size / 2, y: from.minY + from.height * 0.25 - size / 2, width: size, height: size)
            flights.append(SortFlight(id: index + 1, start: now.addingTimeInterval(0.12 * Double(index + 1)), piece: nil,
                                      from: token, to: target(part.destination), velocity: velocity,
                                      light: part.destination.light, core: part.destination.core, key: key(part.destination)))
        }
        self.flights = flights
        for flight in flights {
            Task {
                try? await Task.sleep(for: .seconds(flight.start.timeIntervalSince(now) + SortFlight.duration - 0.03))
                pulses[flight.key, default: 0] += 1
                swallows += 1
            }
        }
        let end = (flights.map { $0.start.timeIntervalSince(now) }.max() ?? 0) + SortFlight.duration
        Task {
            try? await Task.sleep(for: .seconds(end + 0.12))
            withAnimation(.easeOut(duration: 0.25)) { model.sorted() }
            self.flights = []
            sorting = false
        }
    }
}

// MARK: - Pieces of picture

/// A frame drawn with the same aspect fill as the camera preview, so a held frame does not jump.
struct SortFrameImage: View {
    let image: CGImage
    let view: CGSize

    var body: some View {
        let rect = SortGeometry.fill(view: view, buffer: CGSize(width: image.width, height: image.height)).drawnRect
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .frame(width: view.width, height: view.height, alignment: .topLeading)
    }
}

struct SortPiece {
    let image: CGImage
    let rect: CGRect
    /// The ring's contents, shown as a disc, when there is no cut-out.
    let round: Bool
}

struct SortPieceImage: View {
    let piece: SortPiece

    var body: some View {
        let image = Image(decorative: piece.image, scale: 1).resizable().interpolation(.high)
            .frame(width: piece.rect.width, height: piece.rect.height)
        if piece.round {
            image.clipShape(Circle())
        } else {
            image
        }
    }
}

// MARK: - The ring

/// One ring of Liquid Glass. Hunting it is faint and breathes slowly; locked it springs on with a short
/// flash and takes the bin's lid colour as light.
struct SortRing: View {
    enum State: Equatable {
        case hunting
        case locked(Color)
        /// A cut-out outline is drawn and carries the colour: the ring is a thin neutral line.
        case outlined
    }

    let rect: CGRect
    let state: State
    let serial: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @SwiftUI.State private var breathe = false
    @SwiftUI.State private var flash = 0.0

    private var locked: Bool { if case .locked = state { return true } else { return false } }
    private var outlined: Bool { state == .outlined }
    private var light: Color { if case .locked(let color) = state { return color } else { return .white } }

    var body: some View {
        let thickness: CGFloat = locked ? 11.5 : 7
        let diameter = rect.width
        ZStack {
            if outlined {
                Circle()
                    .strokeBorder(Lens.paper.opacity(0.38), lineWidth: 1.5)
                    .frame(width: diameter, height: diameter)
                    .transition(.opacity)
            } else {
                glassRing(thickness: thickness, diameter: diameter)
                    .transition(.opacity)
            }
        }
        .frame(width: diameter, height: diameter)
        .opacity(locked || outlined ? 1 : (breathe ? 0.58 : 0.40))
        .scaleEffect(locked || outlined ? 1 : (breathe ? 1.012 : 0.985))
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.46, dampingFraction: 0.66), value: locked)
        .animation(.easeOut(duration: 0.3), value: outlined)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { breathe = true }
        }
        .onChange(of: serial) { _, _ in
            guard locked, !reduceMotion else { return }
            flash = 0
            withAnimation(.easeOut(duration: 0.10).delay(0.02)) { flash = 1 }
            withAnimation(.easeIn(duration: 0.42).delay(0.14)) { flash = 0 }
        }
    }

    @ViewBuilder
    private func glassRing(thickness: CGFloat, diameter: CGFloat) -> some View {
        ZStack {
            // the bin's light, gathered in the glass
            Circle()
                .stroke(light.opacity(locked ? 0.55 : 0), lineWidth: thickness + 6)
                .frame(width: diameter - thickness, height: diameter - thickness)
                .blur(radius: 9)
                .blendMode(.plusLighter)
            Color.clear
                .frame(width: diameter, height: diameter)
                .glassEffect(.clear.tint(locked ? light.opacity(0.28) : .clear), in: Annulus(thickness: thickness))
            // rim light, brightest at the upper left where the window is
            Circle()
                .strokeBorder(AngularGradient(stops: [.init(color: .white.opacity(0.10), location: 0), .init(color: .white.opacity(0.16), location: 0.36),
                                                      .init(color: .white.opacity(0.85), location: 0.60), .init(color: .white.opacity(0.22), location: 0.80),
                                                      .init(color: .white.opacity(0.10), location: 1)], center: .center), lineWidth: 1.3)
                .frame(width: diameter, height: diameter)
            Circle()
                .strokeBorder(locked ? light.opacity(0.9) : Color.white.opacity(0.35), lineWidth: 1)
                .frame(width: diameter - thickness * 2, height: diameter - thickness * 2)
            if flash > 0.01 {
                Circle()
                    .stroke(Color.white.opacity(0.75 * flash), lineWidth: thickness * 0.55)
                    .frame(width: diameter - thickness, height: diameter - thickness)
                    .blur(radius: 3)
                    .blendMode(.plusLighter)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

/// The cut-out's outline, drawn on in about 0.38 s: a 2.5 pt line in the bin's light over a dark
/// hairline, with a soft glow. A second loop follows 80 ms later.
struct SortOutline: View {
    let loops: [[CGPoint]]
    let lights: [Color]
    let serial: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        ZStack {
            ForEach(Array(loops.enumerated()), id: \.offset) { index, loop in
                let path = OutlinePath.path(loop)
                let light = lights.indices.contains(index) ? lights[index] : Lens.pale
                let animation: Animation = reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.38).delay(0.08 * Double(index))
                ZStack {
                    path.trim(from: 0, to: drawn ? 1 : 0)
                        .stroke(Lens.night.opacity(0.55), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    path.trim(from: 0, to: drawn ? 1 : 0)
                        .stroke(light.opacity(0.75), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                        .blur(radius: 6)
                        .blendMode(.plusLighter)
                    path.trim(from: 0, to: drawn ? 1 : 0)
                        .stroke(light, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                .opacity(reduceMotion ? (drawn ? 1 : 0) : 1)
                .animation(animation, value: drawn)
            }
        }
        .id(serial)
        .onAppear { drawn = true }
    }
}

// MARK: - Flights

struct SortFlight: Identifiable {
    static let duration = 0.74

    let id: Int
    let start: Date
    /// The cut-out or the ring's contents; nil for the small token of a second part.
    let piece: SortPiece?
    let from: CGRect
    let to: CGPoint
    let velocity: CGVector
    let light: Color
    let core: Color
    /// The port's stream raw value, or "tray".
    let key: String

    var p0: CGPoint { CGPoint(x: from.midX, y: from.midY) }

    /// The bend of the path: along the flick, or a small hop with no flick.
    var control: CGPoint {
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > 60 {
            let reach = min(170, 70 + speed * 0.07)
            return CGPoint(x: p0.x + velocity.dx / speed * reach + (to.x - p0.x) * 0.12, y: p0.y + velocity.dy / speed * reach)
        }
        return CGPoint(x: Motion.lerp(p0.x, to.x, 0.35), y: p0.y - 54)
    }

    struct Pose { var centre: CGPoint; var scale: CGFloat; var turn: Double; var alpha: Double; var shadow: Double }

    /// It lifts, rises a little toward you, shrinks along the arc, tips and falls into the port.
    func pose(at date: Date) -> Pose? {
        let u = Motion.clamp(date.timeIntervalSince(start) / Self.duration)
        guard date >= start else { return nil }
        let big = max(from.width, from.height)
        let end = (piece == nil ? 14 : 40) / big
        let side: Double = to.x < p0.x - 12 ? -1 : (to.x > p0.x + 12 ? 1 : 0.4)
        let rise = 0.07 * sin(.pi * Motion.clamp(u / 0.42))
        return Pose(centre: Motion.bezier(p0, control, to, Motion.along(u)),
                    scale: Motion.lerp(1.06, end, Motion.smooth(pow(u, 1.45))) + CGFloat(rise),
                    turn: side * 34 * Motion.smooth(u * 1.05),
                    alpha: 1 - Motion.smooth((u - 0.84) / 0.16),
                    shadow: 1 - u)
    }
}

/// Things on their way to a port, and the wake of light they leave.
struct SortFlightsView: View {
    let flights: [SortFlight]

    var body: some View {
        if !flights.isEmpty {
            TimelineView(.animation) { timeline in
                let now = timeline.date
                ZStack(alignment: .topLeading) {
                    trails(now, fine: false).blur(radius: 8)
                    trails(now, fine: true).blur(radius: 0.8)
                    ForEach(flights) { flight in
                        if let pose = flight.pose(at: now) {
                            Group {
                                if let piece = flight.piece {
                                    SortPieceImage(piece: piece)
                                        .shadow(color: Lens.night.opacity(0.55 * pose.shadow), radius: 14, x: 4, y: 12)
                                } else {
                                    Circle()
                                        .fill(flight.core)
                                        .frame(width: flight.from.width, height: flight.from.height)
                                        .shadow(color: flight.light, radius: 8)
                                }
                            }
                            .scaleEffect(pose.scale)
                            .rotationEffect(.degrees(pose.turn))
                            .opacity(pose.alpha)
                            .position(pose.centre)
                        }
                    }
                }
            }
        }
    }

    private func trails(_ now: Date, fine: Bool) -> some View {
        Canvas { context, _ in
            for flight in flights where now > flight.start {
                let u = Motion.clamp(now.timeIntervalSince(flight.start) / SortFlight.duration)
                let s = Motion.along(u)
                let tail = max(0, s - (fine ? 0.46 : 0.56))
                let fade = (1 - Motion.smooth((u - 0.88) / 0.12)) * Motion.smooth(u * 6)
                let size = Double(max(flight.from.width, flight.from.height)) * Double(flight.pose(at: now)?.scale ?? 1)
                let steps = 24
                for i in 0..<steps {
                    let a = tail + (s - tail) * Double(i) / Double(steps)
                    let b = tail + (s - tail) * Double(i + 1) / Double(steps)
                    var segment = Path()
                    segment.move(to: Motion.bezier(flight.p0, flight.control, flight.to, a))
                    segment.addLine(to: Motion.bezier(flight.p0, flight.control, flight.to, b))
                    let k = Double(i + 1) / Double(steps)
                    if fine {
                        context.stroke(segment, with: .color(flight.core.opacity(0.85 * pow(k, 1.6) * fade)),
                                       style: StrokeStyle(lineWidth: 1 + 2.2 * k, lineCap: .round))
                    } else {
                        context.stroke(segment, with: .color(flight.light.opacity(0.70 * pow(k, 1.3) * fade)),
                                       style: StrokeStyle(lineWidth: 2 + size * 0.30 * k, lineCap: .round))
                    }
                }
            }
        }
        .blendMode(.plusLighter)
    }
}

/// Where each port and the tray sit, so flights know where to go.
struct SortTargetKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    func sortTarget(_ key: String) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: SortTargetKey.self, value: [key: geo.frame(in: .named(SortViewfinder.space))])
            }
        }
    }
}
