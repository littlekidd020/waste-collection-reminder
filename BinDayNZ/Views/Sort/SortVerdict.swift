import LensCore
import SwiftUI

/// The verdict over the picture. Its first line starts at the same height in every state: the
/// thing's name (with "Not this?"), then the bin, one sentence and the rule that decided it.
struct SortVerdictContent: View {
    let model: SortModel
    let unsureTitle: String
    /// True when the full rule lines would not fit: one "See the rule" row stands in for them.
    var compactRule = false
    let openList: () -> Void
    let notThis: () -> Void
    /// Drops the reading and reads the next frame: the same as tapping the ring.
    let lookAgain: () -> Void
    let openSource: (URL) -> Void
    let openRules: () -> Void

    var body: some View {
        switch model.phase {
        case .locked:
            if let lock = model.lock {
                locked(lock)
            }
        case .unsure:
            unsure
        default:
            EmptyView()
        }
    }

    // MARK: Locked

    @ViewBuilder
    private func locked(_ lock: SortModel.Lock) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            thingRow(lock.item)
                .arrive(0)
            switch lock.outcome {
            case .question(let question):
                asking(question)
            case .verdict(let verdict):
                if verdict.isSplit {
                    split(verdict)
                } else if let part = verdict.parts.first {
                    single(part)
                }
            }
        }
    }

    private func title(_ part: LensPart) -> String {
        guard let lock = model.lock else { return part.destinationTitle }
        return part.title(lock.item, answers: lock.answers)
    }

    private func thingRow(_ item: LensItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(item.name.current)
                .lensLabel(13)
                .lineLimit(2)
                .accessibilityLabel(item.name.current)
                .accessibilityIdentifier("sortThing")
            Spacer(minLength: 8)
            Button(action: notThis) {
                Text(L("Not this?"))
                    .kerbFont(13, .semibold, relativeTo: .footnote)
                    .foregroundStyle(Lens.paper)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 30)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // a 44 pt target that takes only the capsule's 30 pt in the layout
            .padding(.vertical, -7)
            .accessibilityHint(L("Shows other things it could be, and the list"))
            Button(action: lookAgain) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Lens.paper)
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .padding(7)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-7)
            .accessibilityLabel(L("Look again"))
            .accessibilityHint(L("Drops this answer and reads the camera again"))
            .accessibilityIdentifier("sortLookAgain")
        }
    }

    /// A small glass capsule with a symbol, for the unsure state's way out.
    private func capsule(_ title: String, systemImage: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .kerbFont(15, .semibold, relativeTo: .subheadline)
            }
            .foregroundStyle(Lens.paper)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .glassEffect(.regular.interactive(), in: Capsule())
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -6)
        .accessibilityIdentifier(id)
    }

    private func single(_ part: LensPart) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title(part))
                .kerbFont(44, .bold, relativeTo: .largeTitle)
                .foregroundStyle(Lens.paper)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sortBin")
                .arrive(1)
            Text(part.instruction.current)
                .kerbFont(17, relativeTo: .body)
                .foregroundStyle(Lens.paper.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
                .accessibilityIdentifier("sortSentence")
                .arrive(2)
            Group {
                if compactRule { seeTheRule } else { ruleLine(part.rule) }
            }
            .padding(.top, 8)
            .arrive(3)
        }
    }

    private func split(_ verdict: LensVerdict) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(verdict.parts.enumerated()), id: \.element.id) { index, part in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(title(part))
                            .kerbFont(30, .bold, relativeTo: .title)
                            .foregroundStyle(Lens.paper)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(part.name.current)
                            .lensLabel(12)
                            .lineLimit(1)
                    }
                    Text(part.instruction.current)
                        .kerbFont(17, relativeTo: .body)
                        .foregroundStyle(Lens.paper.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(part.name.current): \(title(part)). \(part.instruction.current)")
                .accessibilityIdentifier("sortBin")
                .arrive(1 + index)
            }
            Group {
                if compactRule { seeTheRule } else { ruleLines(verdict.parts.map(\.rule)) }
            }
            .arrive(1 + verdict.parts.count)
        }
    }

    private func asking(_ question: LensQuestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question.text.current)
                .kerbFont(30, .bold, relativeTo: .title)
                .foregroundStyle(Lens.paper)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sortQuestion")
                .arrive(1)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    answerButton(L("Yes"), yes: true)
                    answerButton(L("No"), yes: false)
                }
            }
            .arrive(2)
        }
    }

    private func answerButton(_ title: String, yes: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { model.answer(yes) }
        } label: {
            Text(title)
                .kerbFont(20, .semibold, relativeTo: .title3)
                .foregroundStyle(Lens.paper)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(Lens.paper)
    }

    // MARK: Rule lines

    /// Stands in for the rule lines when they would not fit; opens the sheet that lists them in full.
    private var seeTheRule: some View {
        Button(action: openRules) {
            HStack(spacing: 6) {
                Text(L("See the rule"))
                    .kerbFont(15, .semibold, relativeTo: .subheadline)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Lens.quiet)
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // a 44 pt target that takes about one line in the layout
        .padding(.vertical, -9)
        .accessibilityHint(L("Shows the rule and its sources"))
        .accessibilityIdentifier("sortSeeRule")
    }

    @ViewBuilder
    private func ruleLines(_ rules: [LensRule]) -> some View {
        // one line per distinct rule; a split's two parts often share a source
        let distinct = rules.reduce(into: [LensRule]()) { if !$0.contains($1) { $0.append($1) } }
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(distinct.enumerated()), id: \.offset) { _, rule in ruleLine(rule) }
        }
    }

    @ViewBuilder
    private func ruleLine(_ rule: LensRule) -> some View {
        let label = Text(verbatim: "\(rule.line.current) · \(rule.source.title.current)")
            .kerbFont(13, relativeTo: .footnote)
            .foregroundStyle(Lens.quiet)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        if let url = rule.source.url {
            Button { openSource(url) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    label
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Lens.quiet)
                }
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Rule: %@. Source: %@", rule.line.current, rule.source.title.current))
            .accessibilityHint(L("Opens the source"))
            .accessibilityAddTraits(.isLink)
        } else {
            label
                .accessibilityLabel(L("Rule: %@. Source: %@", rule.line.current, rule.source.title.current))
        }
    }

    // MARK: Unsure

    private var unsure: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(unsureTitle)
                .kerbFont(30, .bold, relativeTo: .title)
                .foregroundStyle(Lens.paper)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sortUnsure")
                .arrive(0)
            if !model.candidates.isEmpty {
                Text(L("Is it one of these?"))
                    .lensLabel(13)
                    .padding(.bottom, -6)
                    .arrive(1)
                GlassEffectContainer(spacing: 8) {
                    LeadingFlow(spacing: 8, rowSpacing: 8) {
                        ForEach(model.candidates) { item in
                            Button {
                                withAnimation(.easeOut(duration: 0.2)) { model.choose(item) }
                            } label: {
                                Text(item.name.current)
                                    .kerbFont(17, .semibold, relativeTo: .body)
                                    .foregroundStyle(Lens.paper)
                                    .padding(.horizontal, 4)
                                    .frame(minHeight: 32)
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .accessibilityHint(L("Shows where it goes"))
                            .accessibilityIdentifier("sortCandidate")
                        }
                    }
                }
                .arrive(1)
            }
            HStack(spacing: 8) {
                if model.correcting, let back = model.setAside {
                    capsule(L("Back"), systemImage: "chevron.left", id: "sortBack") {
                        withAnimation(.easeOut(duration: 0.2)) { model.back() }
                    }
                    .accessibilityLabel(L("Back to %@", back.item.name.current))
                }
                capsule(L("Look again"), systemImage: "arrow.counterclockwise", id: "sortLookAgain", action: lookAgain)
                    .accessibilityHint(L("Reads the camera again"))
            }
            .padding(.top, 2)
            .arrive(2)
            Button(action: openList) {
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet")
                    Text(L("Find it in the list"))
                }
                .kerbFont(15, .semibold, relativeTo: .subheadline)
                .foregroundStyle(Lens.paper)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // a 44 pt target that takes about one line in the layout
            .padding(.vertical, -9)
            .padding(.top, 4)
            .arrive(3)
        }
    }
}

/// Lays children out in rows from the leading edge, wrapping like words.
struct LeadingFlow: Layout {
    var spacing: CGFloat = 8
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += row + rowSpacing; row = 0 }
            row = max(row, size.height)
            x += size.width + spacing
            widest = max(widest, x - spacing)
        }
        return CGSize(width: width == .infinity ? widest : width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += row + rowSpacing; row = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

// MARK: - Arrival

/// A line arriving: up 12 pt out of a 5 pt blur, 55 ms after the line before it. A fade with Reduce Motion.
private struct Arrive: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 12)
            .blur(radius: shown || reduceMotion ? 0 : 5)
            .onAppear {
                let animation: Animation = reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.36).delay(0.055 * Double(index))
                withAnimation(animation) { shown = true }
            }
    }
}

extension View {
    fileprivate func arrive(_ index: Int) -> some View { modifier(Arrive(index: index)) }
}

// MARK: - Ports

/// One glass capsule per stream the household has, on one line at one size. Only the matching port is
/// lit, in its lid colour, and only a lit port is a button. Scrolls sideways when the names would not fit.
struct SortPorts: View {
    let ports: [LensStream]
    let lit: [LensStream]
    let pulses: [String: Int]
    let available: CGFloat
    let height: CGFloat
    let sort: () -> Void

    private let spacing: CGFloat = 10
    private let minimum: CGFloat = 104

    var body: some View {
        let count = CGFloat(max(ports.count, 1))
        let fitted = (available - spacing * (count - 1)) / count
        let fits = fitted >= minimum
        let width = fits ? fitted : 124
        GlassEffectContainer(spacing: spacing) {
            if fits {
                row(width)
            } else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        row(width)
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()
                    .onChange(of: lit) { _, lit in
                        if let first = lit.first { withAnimation { reader.scrollTo(first.rawValue, anchor: .center) } }
                    }
                }
            }
        }
    }

    private func row(_ width: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(ports, id: \.self) { stream in
                SortPort(bin: stream.binType, lit: lit.contains(stream), pulse: pulses[stream.rawValue, default: 0], sort: sort)
                    .frame(width: width, height: height)
                    .sortTarget(stream.rawValue)
                    .id(stream.rawValue)
            }
        }
    }
}

struct SortPort: View {
    let bin: BinType
    let lit: Bool
    let pulse: Int
    let sort: () -> Void

    var body: some View {
        Button(action: sort) {
            ZStack {
                // the lamp in the lid colour, under the glass
                Ellipse()
                    .fill(RadialGradient(colors: [bin.lensLight.opacity(0.72), bin.lensLight.opacity(0)], center: .center, startRadius: 0, endRadius: 52))
                    .frame(width: 110, height: 56)
                    .offset(y: 22)
                    .blendMode(.plusLighter)
                    .opacity(lit ? 1 : 0)
                Capsule()
                    .fill(bin.lensCore)
                    .frame(width: 48, height: 2.5)
                    .blur(radius: 1.2)
                    .offset(y: 19)
                    .blendMode(.plusLighter)
                    .opacity(lit ? 1 : 0)
                Text(bin.displayName)
                    .kerbFont(15, .semibold, relativeTo: .subheadline)
                    // unlit stays at 4.5:1 or better on its glass, quieter than a lit port by weight of light
                    .foregroundStyle(Lens.paper.opacity(lit ? 1 : 0.74))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .offset(y: -1.5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(Capsule())
            .contentShape(Capsule())
            .keyframeAnimator(initialValue: PortPulse(), trigger: pulse) { content, value in
                content
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(value.ring), lineWidth: 1.5)
                            .scaleEffect(value.spread)
                    }
                    .brightness(value.flare)
            } keyframes: { _ in
                KeyframeTrack(\.ring) {
                    LinearKeyframe(0.6, duration: 0.02)
                    LinearKeyframe(0, duration: 0.6)
                }
                KeyframeTrack(\.spread) {
                    LinearKeyframe(0.3, duration: 0.01)
                    CubicKeyframe(1.15, duration: 0.6)
                }
                KeyframeTrack(\.flare) {
                    LinearKeyframe(0.25, duration: 0.05)
                    CubicKeyframe(0, duration: 0.5)
                }
            }
        }
        // a style of its own: the plain style dims a disabled label, which took unlit ports under 4.5:1
        .buttonStyle(PortButtonStyle())
        .glassEffect(.clear.tint(bin.lensLight.opacity(lit ? 0.22 : 0)).interactive(lit), in: Capsule())
        .shadow(color: bin.lensLight.opacity(lit ? 0.40 : 0), radius: 15, y: 3)
        .disabled(!lit)
        .animation(.easeOut(duration: 0.3), value: lit)
        .accessibilityLabel(bin.displayName)
        .accessibilityHint(lit ? L("Double tap to put it in this bin") : "")
        .accessibilityIdentifier("port-\(bin.rawValue)")
    }
}

/// Draws the label as given, enabled or not; only a press changes it.
private struct PortButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct PortPulse {
    var ring = 0.0
    var spread: CGFloat = 1
    var flare = 0.0
}

// MARK: - The tray

/// One full-width glass row above the ports for a part no kerbside bin takes: the drop-off at the
/// leading side, "Where?" at the trailing side when there is a link. Tapping the row sets the thing aside.
struct SortTray: View {
    let dropOff: LensDropOff
    let pulse: Int
    let height: CGFloat
    let sort: () -> Void
    let openLink: (URL) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: sort) {
                HStack(spacing: 12) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Lens.pale)
                    Text(dropOff.name.current)
                        .kerbFont(15, .semibold, relativeTo: .subheadline)
                        .foregroundStyle(Lens.paper)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dropOff.name.current)
            .accessibilityHint(L("Double tap to set it aside for a drop-off"))
            .accessibilityIdentifier("sortTray")
            if let link = dropOff.link {
                Button { openLink(link) } label: {
                    Text(L("Where?"))
                        .kerbFont(13, .semibold, relativeTo: .footnote)
                        .foregroundStyle(Lens.paper)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 32)
                        .glassEffect(.regular.interactive(), in: Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .accessibilityLabel(L("Where is the %@?", dropOff.name.current))
            }
        }
        .frame(height: height)
        .keyframeAnimator(initialValue: 0.0, trigger: pulse) { content, flare in
            content.brightness(flare)
        } keyframes: { _ in
            LinearKeyframe(0.22, duration: 0.05)
            CubicKeyframe(0, duration: 0.5)
        }
        .glassEffect(.clear.tint(Lens.pale.opacity(0.10)), in: Capsule())
        .sortTarget("tray")
    }
}

// MARK: - The rule sheet

/// Each part's rule line and every source behind it, for when the lines do not fit over the picture.
struct SortRuleSheet: View {
    let item: LensItem
    let parts: [LensPart]
    let answers: [String: Bool]
    @Environment(\.dismiss) private var dismiss
    @State private var safari: GuideLink?

    var body: some View {
        NavigationStack {
            List {
                ForEach(parts) { part in
                    Section {
                        Text(part.rule.line.current)
                            .kerbFont(17, relativeTo: .body)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("ruleLine")
                        ForEach(sources(part)) { source in
                            if let url = source.url {
                                Button { safari = GuideLink(url: url) } label: {
                                    HStack {
                                        Text(source.title.current)
                                            .kerbFont(15, relativeTo: .subheadline)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 8)
                                        Image(systemName: "arrow.up.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                                }
                                .accessibilityHint(L("Opens the source"))
                                .accessibilityAddTraits(.isLink)
                            } else {
                                Text(source.title.current)
                                    .kerbFont(15, relativeTo: .subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(verbatim: parts.count > 1 ? "\(part.name.current) · \(part.title(item, answers: answers))" : part.title(item, answers: answers))
                    }
                }
            }
            .navigationTitle(L("The rule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    /// The part's sources from the catalogue; the rule's own source when the catalogue lists none.
    private func sources(_ part: LensPart) -> [LensSource] {
        let listed = LensEngine.shared.sources(for: item, partID: part.id, answers: answers)
        return listed.isEmpty ? [part.rule.source] : listed
    }
}
