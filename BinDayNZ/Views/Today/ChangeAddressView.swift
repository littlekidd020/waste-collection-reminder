import SwiftUI
import SwiftData
import CoreLocation

struct ChangeAddressView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @State private var address = ""
    @State private var coordinate: CLLocationCoordinate2D?
    @State private var council: Council?
    @State private var councilHint: Council?
    @State private var councilSuggested = false
    /// The council is still the saved one: a new address's council replaces it, as the person may have moved.
    @State private var councilFromProfile = false
    @State private var zone: CollectionZone?
    @State private var scheduleAddress = ""
    @State private var scheduleSheet: ScheduleEntrySheet?
    @State private var saving = false
    @State private var initialized = false
    @State private var reviewed = false
    @State private var error: String?
    /// Dates from council open data for a newly selected address, when its council publishes them.
    @State private var proposal: AddressScheduleProposal?
    /// The saved schedule and the lookup key of the saved address, so a draft can be undone.
    @State private var savedZone: CollectionZone?
    @State private var savedKey: String?

    private var scheduleForAddress: CollectionZone? {
        if council?.id == CouncilDirectory.auckland.id, address != scheduleAddress { return nil }
        return zone
    }

    private var showsProposal: Bool { proposal?.matches(zone) == true }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    AddressEntryView(address: $address, coordinate: $coordinate, councilHint: $councilHint)
                    CouncilRow(council: Binding(get: { council }, set: { council = $0; councilSuggested = false; councilFromProfile = false; reviewed = false }), suggested: councilSuggested)
                    ScheduleEntryActions(zone: scheduleForAddress, council: council,
                                         isChangingSchedule: true,
                                         editorIntro: showsProposal ? proposal?.editorIntro : nil,
                                         sheet: $scheduleSheet)
                    if let schedule = scheduleForAddress {
                        let details = CollectionBinRow.details(for: schedule)
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(schedule.schedules) { entry in
                                CollectionBinRow(bin: entry.binType, detail: details[entry.binType])
                            }
                        }
                        if showsProposal, !reviewed, let proposal {
                            ProposalSourceNote(proposal: proposal)
                        }
                    }
                    Hairline()
                    Text(L("Review the dates whenever your property or collection service changes."))
                        .kerbFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let error { Text(error).foregroundStyle(Palette.attention) }
                    if saving { ProgressView(L("Saving schedule")).foregroundStyle(Palette.muted) }
                }
                .frame(maxWidth: 600, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .background { LinenGround() }
            .scheduleEntrySheet($scheduleSheet, zone: scheduleForAddress, council: council, address: address) { schedule in
                zone = schedule
                scheduleAddress = address
                reviewed = true
            }
            .navigationTitle(L("Change schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save")) { Task { await save() } }
                        .disabled(saving || !reviewed || scheduleForAddress?.isValid != true || council == nil)
                }
            }
            .interactiveDismissDisabled(saving)
            .tint(Palette.accent)
            .onAppear {
                guard !initialized, let profile = profiles.first else { return }
                initialized = true
                address = profile.address ?? ""
                scheduleAddress = address
                var savedCoordinate: CLLocationCoordinate2D?
                if let latitude = profile.latitude, let longitude = profile.longitude { savedCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
                coordinate = savedCoordinate
                zone = DataService.shared.zone(for: profile)
                council = DataService.shared.council(for: profile)
                councilFromProfile = council != nil
                savedZone = zone
                savedKey = AddressScheduleProposal.key(for: savedCoordinate, councilID: council?.id)
            }
            .onChange(of: address) { _, _ in reviewed = false }
            .task(id: AddressScheduleProposal.key(for: coordinate, councilID: council?.id)) {
                await lookUpSchedule()
            }
            .onChange(of: councilHint) { _, hint in
                // The address only suggests: a council picked on this screen is kept.
                guard let hint, council == nil || councilSuggested || councilFromProfile else { return }
                council = hint; councilSuggested = true; councilFromProfile = false; reviewed = false
            }
        }
    }

    /// Fills in the dates when a newly selected address falls in a council's published collection
    /// areas. The saved address keeps its confirmed schedule; when the address changes again to one
    /// without published dates, the saved schedule comes back in place of the draft.
    @MainActor private func lookUpSchedule() async {
        guard initialized, let coordinate, let councilID = council?.id else { return }
        var found: AddressScheduleProposal?
        if AddressScheduleProposal.key(for: coordinate, councilID: councilID) != savedKey {
            found = await AddressScheduleService.shared.proposal(at: coordinate, address: address, councilID: councilID)
        }
        guard !Task.isCancelled else { return }
        let wasShowingProposal = showsProposal
        proposal = found
        guard !reviewed else { return }
        if let found {
            zone = found.zone
        } else if wasShowingProposal {
            zone = savedZone
        }
    }

    @MainActor private func save() async {
        guard let profile = profiles.first, let zone = scheduleForAddress else { return }
        saving = true
        defer { saving = false }
        do {
            try await ScheduleCoordinator.shared.save(zone: zone, council: council, address: address, coordinate: coordinate, profile: profile, context: context)
            dismiss() // Integration errors are visible in Today/Settings; the schedule did save.
        } catch { self.error = L("Your schedule could not be saved. Please try again.") }
    }
}
