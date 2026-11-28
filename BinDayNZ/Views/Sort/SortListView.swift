import LensCore
import SwiftUI
import UIKit

/// The list behind the camera: search, the last things sorted, every thing the catalogue knows
/// grouped by family with where it goes, and the Bin guide. Gives the same verdicts as the camera.
struct SortListView: View {
    let household: LensHousehold
    let council: Council?
    let log: LensLog

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var path: [LensItem] = []

    private var engine: LensEngine { .shared }
    private var language: LensLanguage { LensLanguage(code: LanguageManager.shared.currentCode) }
    private var recent: [(LensLogEntry, LensItem)] {
        Array(log.entries.compactMap { entry in engine.item(id: entry.itemID).map { (entry, $0) } }.prefix(5))
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    if !recent.isEmpty {
                        Section {
                            ForEach(recent, id: \.0.id) { entry, item in
                                NavigationLink(value: item) { recentRow(entry, item) }
                                    .listRowInsets(.vertical, 4)
                            }
                        } header: { KerbSectionHeader(L("Last sorted")) }
                        .kerbFormRows()
                    }
                    Section {
                        NavigationLink {
                            GuideView()
                                .navigationTitle(L("Bin guide"))
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            Label {
                                Text(L("Bin guide")).foregroundStyle(Palette.ink)
                            } icon: {
                                Image(systemName: "book").foregroundStyle(Palette.muted)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                        }
                    } header: { KerbSectionHeader(L("Your bins")) } footer: {
                        Text(L("What each of your council's bins takes, with the council's own pages."))
                            .kerbFootnote()
                    }
                    .kerbFormRows()
                    ForEach(engine.groups) { group in
                        let items = engine.items.filter { $0.groupID == group.id }
                            .sorted { $0.name.string(language).localizedCompare($1.name.string(language)) == .orderedAscending }
                        if !items.isEmpty {
                            Section {
                                ForEach(items) { item in
                                    NavigationLink(value: item) { SortItemRow(item: item, household: household) }
                                    .listRowInsets(.vertical, 4)
                                }
                            } header: { KerbSectionHeader(group.name.current) }
                            .kerbFormRows()
                        }
                    }
                } else {
                    let results = engine.search(query, language: language)
                    if results.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .listRowBackground(Color.clear)
                    } else {
                        Section {
                            ForEach(results) { item in
                                NavigationLink(value: item) { SortItemRow(item: item, household: household) }
                                    .listRowInsets(.vertical, 4)
                            }
                        }
                        .kerbFormRows()
                    }
                }
            }
            .kerbFormGround()
            .environment(\.defaultMinListRowHeight, 44)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("Search things"))
            .navigationTitle(L("What bin?"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: LensItem.self) { item in
                SortItemView(item: item, household: household)
            }
            #if DEBUG
            .onAppear { if let id = LensDebug.openItem, let item = engine.item(id: id) { path = [item] } }
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .tint(Palette.accent)
    }

    private func recentRow(_ entry: LensLogEntry, _ item: LensItem) -> some View {
        HStack(spacing: 14) {
            Group {
                if let url = log.thumbnailURL(for: entry), let image = UIImage(contentsOfFile: url.path) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    LidSphere(bin: entry.stream?.binType, size: 18)
                }
            }
            .frame(width: 40, height: 40)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name.current)
                    .kerbFont(17, relativeTo: .body)
                    .foregroundStyle(Palette.ink)
                Text(entry.stream?.binType.displayName ?? L("No bin"))
                    .kerbFont(13, relativeTo: .footnote)
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

/// A thing's name with a lid sphere for where it goes in this household. Grey when it depends.
struct SortItemRow: View {
    let item: LensItem
    let household: LensHousehold

    private var parts: [LensPart]? {
        if case .verdict(let verdict) = LensEngine.shared.outcome(for: item, household: household) { return verdict.parts }
        return nil
    }

    private var summary: String {
        guard let parts else { return L("It depends") }
        return parts.map { $0.title(item) }.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(item.name.current)
                .kerbFont(17, relativeTo: .body)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                if let parts {
                    ForEach(parts) { part in LidSphere(bin: part.destination.bin, size: 14) }
                } else {
                    LidSphere(bin: nil, size: 14)
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name.current), \(summary)")
    }
}

/// A thing's page: the same verdict the camera gives, with the rule and its source, and the question
/// inline when the rules need one answer.
struct SortItemView: View {
    let item: LensItem
    let household: LensHousehold

    @State private var answers: [String: Bool] = [:]
    @State private var safari: GuideLink?

    private var outcome: LensOutcome { LensEngine.shared.outcome(for: item, household: household, answers: answers) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name.current)
                    .kerbLabel(13)
                    .padding(.bottom, 6)
                switch outcome {
                case .question(let question):
                    VStack(alignment: .leading, spacing: 16) {
                        Text(question.text.current)
                            .kerbFont(30, .bold, relativeTo: .title)
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("itemQuestion")
                        HStack(spacing: 10) {
                            answer(L("Yes"), true)
                            answer(L("No"), false)
                        }
                    }
                case .verdict(let verdict):
                    VStack(alignment: .leading, spacing: verdict.isSplit ? 22 : 0) {
                        ForEach(verdict.parts) { part in
                            partView(part, split: verdict.isSplit)
                        }
                    }
                    if !answers.isEmpty {
                        Button(L("Answer again")) { withAnimation { answers = [:] } }
                            .kerbFont(15, .semibold, relativeTo: .subheadline)
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                            .padding(.top, 12)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: 600, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background { LinenGround() }
        .navigationTitle(item.name.current)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $safari) { SafariView(url: $0.url).ignoresSafeArea() }
    }

    private func partView(_ part: LensPart, split: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if split {
                Text(part.name.current).kerbLabel(12)
            }
            HStack(alignment: .center, spacing: 12) {
                LidSphere(bin: part.destination.bin, size: split ? 20 : 26)
                Text(part.title(item, answers: answers))
                    .kerbFont(split ? 30 : 44, .bold, relativeTo: .largeTitle)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("itemBin")
            Text(part.instruction.current)
                .kerbFont(17, relativeTo: .body)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let other = LensEngine.shared.alternativeDropOff(for: item, partID: part.id, answers: answers) {
                alternative(other)
            }
            // the drop-off line, unless the headline already says it ("Ask your council")
            if case .noBin(let dropOff) = part.destination, dropOff.link != nil || dropOff.name.current != part.title(item, answers: answers) {
                HStack(spacing: 8) {
                    Image(systemName: "tray.and.arrow.down").foregroundStyle(Palette.muted)
                    Text(dropOff.name.current).foregroundStyle(Palette.ink)
                    if let link = dropOff.link {
                        Button(L("Where?")) { safari = GuideLink(url: link) }
                            .foregroundStyle(Palette.accent)
                            .frame(minHeight: 44)
                    }
                }
                .kerbFont(15, .semibold, relativeTo: .subheadline)
            }
            ruleView(part.rule)
                .padding(.top, 4)
        }
    }

    /// A quiet second way: a drop-off offered beside the kerbside bin.
    @ViewBuilder
    private func alternative(_ dropOff: LensDropOff) -> some View {
        let label = Text(L("Or: %@", dropOff.name.current))
            .kerbFont(15, relativeTo: .subheadline)
            .multilineTextAlignment(.leading)
        if let link = dropOff.link {
            Button { safari = GuideLink(url: link) } label: {
                HStack(spacing: 4) {
                    label
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Palette.accent)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ScaleButtonStyle())
            .accessibilityAddTraits(.isLink)
            .accessibilityIdentifier("itemAlternative")
        } else {
            label
                .foregroundStyle(Palette.muted)
                .accessibilityIdentifier("itemAlternative")
        }
    }

    private func ruleView(_ rule: LensRule) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(rule.line.current)
                .kerbFont(13, relativeTo: .footnote)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let url = rule.source.url {
                Button { safari = GuideLink(url: url) } label: {
                    Text(L("Source: %@", rule.source.title.current))
                        .kerbFont(13, .medium, relativeTo: .footnote)
                        .foregroundStyle(Palette.accent)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ScaleButtonStyle())
                .accessibilityAddTraits(.isLink)
            } else {
                Text(L("Source: %@", rule.source.title.current))
                    .kerbFont(13, relativeTo: .footnote)
                    .foregroundStyle(Palette.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func answer(_ title: String, _ yes: Bool) -> some View {
        Button {
            guard case .question(let question) = outcome else { return }
            withAnimation(.easeOut(duration: 0.2)) { answers[question.id] = yes }
        } label: {
            Text(title)
                .kerbFont(17, .semibold, relativeTo: .headline)
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier(yes ? "itemYes" : "itemNo")
    }
}
