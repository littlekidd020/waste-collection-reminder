import LensCore
import SwiftUI

/// The licences of what the app ships for Sort (the recognition model and the weights it comes from),
/// one section each: the title as the header and the full text below, small and selectable. The
/// council open data behind suggested collection dates follows, with its CC BY attribution.
struct AcknowledgementsView: View {
    private let licences = LensEngine.shared.licences
    private let collectionAreaSources = CollectionAreaSources.all

    var body: some View {
        List {
            Section {
                Text(L("Sort recognises things with a model made by others. Their licences follow."))
                    .kerbFootnote()
            }
            .kerbFormRows()
            ForEach(licences) { licence in
                Section {
                    Text(verbatim: Self.reflow(licence.text))
                        .kerbFont(12, relativeTo: .caption)
                        .foregroundStyle(Palette.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("licenceText")
                } header: {
                    KerbSectionHeader(licence.title)
                }
                .kerbFormRows()
            }
            if !collectionAreaSources.isEmpty {
                Section {
                    Text(L("Suggested collection dates come from council open data. Bin Day NZ simplified the area boundaries and road lines and worked out each bin's dates from the data."))
                        .kerbFootnote()
                    ForEach(collectionAreaSources, id: \.self) { source in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(source.publisher)
                                .kerbFont(17, .semibold, relativeTo: .headline)
                                .foregroundStyle(Palette.ink)
                            Text(verbatim: source.datasets.joined(separator: ", "))
                                .kerbFont(15, relativeTo: .subheadline)
                                .foregroundStyle(Palette.ink)
                            if let retrieved = CollectionAreaMap.day(source.retrieved) {
                                Text(L("Retrieved %@", collectionDateLabel(retrieved, template: "d MMMM y")))
                                    .kerbFootnote()
                            }
                            Link(L("Open dataset"), destination: source.url)
                                .foregroundStyle(.tint)
                            Link(destination: source.licenceURL) { Text(verbatim: source.licence) }
                                .foregroundStyle(.tint)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    KerbSectionHeader(L("Collection areas"))
                }
                .kerbFormRows()
            }
        }
        .kerbFormGround()
        .navigationTitle(L("Acknowledgements"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The licence files are wrapped at a fixed width with indents; joins each paragraph's lines so
    /// the text wraps to the screen. Words are unchanged; rule lines of "=" or "-" are dropped.
    static func reflow(_ text: String) -> String {
        var paragraphs: [String] = []
        var current: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let isRule = !line.isEmpty && line.allSatisfy { $0 == "=" || $0 == "-" }
            if line.isEmpty || isRule {
                if !current.isEmpty { paragraphs.append(current.joined(separator: " ")); current = [] }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { paragraphs.append(current.joined(separator: " ")) }
        return paragraphs.joined(separator: "\n\n")
    }
}
