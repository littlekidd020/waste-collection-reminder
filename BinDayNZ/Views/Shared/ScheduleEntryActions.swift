import SwiftUI

/// What the schedule entry buttons open: the Auckland Council lookup or the per-bin editor.
/// The screen owns it and presents it with `scheduleEntrySheet` on its root view.
enum ScheduleEntrySheet: Identifiable {
    case lookup
    case editor(ScheduleEntryEditor)

    var id: String {
        switch self {
        case .lookup: return "lookup"
        case .editor: return "editor"
        }
    }
}

struct ScheduleEntryEditor {
    let zone: CollectionZone?
    var intro: String?
}

/// Opens the same schedule editor from setup and from Change schedule.
struct ScheduleEntryActions: View {
    let zone: CollectionZone?
    let council: Council?
    var scheduleReviewed = false
    var isChangingSchedule = false
    /// Shown at the top of the editor, such as where a draft's dates came from.
    var editorIntro: String? = nil
    @Binding var sheet: ScheduleEntrySheet?

    private var offersLookup: Bool { council?.id == CouncilDirectory.auckland.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if offersLookup && zone == nil {
                lookupButton(prominent: true)
                entryButton(L("Set up manually"), prominent: false) { openEditor() }
            } else {
                let needsManualSetup = zone == nil && !isChangingSchedule
                entryButton(needsManualSetup ? L("Set up manually") : L("Review bin schedule"),
                            prominent: needsManualSetup || isChangingSchedule || !scheduleReviewed) { openEditor() }
                if offersLookup {
                    lookupButton(prominent: false)
                }
            }
        }
    }

    private func lookupButton(prominent: Bool) -> some View {
        entryButton(L("Get dates from Auckland Council"), prominent: prominent) { sheet = .lookup }
    }

    @ViewBuilder
    private func entryButton(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            KerbPrimaryButtonLabel(title: title, systemImage: "calendar", prominent: prominent)
        }
        if prominent {
            button
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Palette.accent)
        } else {
            button
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
        }
    }

    private func openEditor() {
        sheet = .editor(ScheduleEntryEditor(zone: zone, intro: editorIntro))
    }
}

extension View {
    /// Presents what `ScheduleEntryActions` opens. Apply it to the screen's root view, not next to the
    /// buttons: presented from inside the screen's content, the editor's menus (Frequency, Collection
    /// day) closed again as soon as they opened.
    func scheduleEntrySheet(_ sheet: Binding<ScheduleEntrySheet?>, zone: CollectionZone?, council: Council?,
                            address: String?, onSave: @escaping (CollectionZone) -> Void) -> some View {
        modifier(ScheduleEntryPresenter(sheet: sheet, zone: zone, council: council, address: address, onSave: onSave))
    }
}

private struct ScheduleEntryPresenter: ViewModifier {
    @Binding var sheet: ScheduleEntrySheet?
    let zone: CollectionZone?
    let council: Council?
    let address: String?
    let onSave: (CollectionZone) -> Void

    @State private var pendingEditor: ScheduleEntryEditor?

    func body(content: Content) -> some View {
        content.sheet(item: $sheet, onDismiss: advanceFromLookup) { sheet in
            switch sheet {
            case .lookup:
                AucklandCollectionLookupView(address: address, onCancel: { self.sheet = nil }, onProposal: { proposal in
                    finishLookup(with: ScheduleEntryEditor(zone: proposal.zone,
                                                           intro: councilIntro(assuming: proposal.assumedFrequencyBins)))
                }, onManual: {
                    finishLookup(with: ScheduleEntryEditor(zone: zone))
                })
            case .editor(let editor):
                ManualScheduleView(
                    initialZone: editor.zone, council: council,
                    intro: editor.intro,
                    onSave: onSave
                )
            }
        }
    }

    private func councilIntro(assuming bins: [BinType]) -> String {
        guard !bins.isEmpty else {
            return L("These dates and frequencies came from Auckland Council's page. Check them before confirming.")
        }
        let names = bins.map(\.displayName)
        let formatter = ListFormatter()
        formatter.locale = LanguageManager.shared.locale
        let list = formatter.string(from: names) ?? names.joined(separator: ", ")
        return L("These dates came from Auckland Council's page. We assumed the collection frequency for %@. Check the dates and frequencies before confirming.", list)
    }

    private func finishLookup(with editor: ScheduleEntryEditor) {
        guard case .lookup? = sheet else { return }
        pendingEditor = editor
        sheet = nil
    }

    private func advanceFromLookup() {
        guard let pendingEditor else { return }
        self.pendingEditor = nil
        sheet = .editor(pendingEditor)
    }
}
