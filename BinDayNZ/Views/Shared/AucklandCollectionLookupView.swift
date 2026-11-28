import SwiftUI
import WebKit

struct AucklandCollectionLookupView: View {
    let address: String?
    let onCancel: () -> Void
    let onProposal: (AucklandCollectionDateParser.Proposal) -> Void
    let onManual: () -> Void

    @State private var state: CouncilPageState = .loading
    @State private var session = AucklandCollectionWebView.Coordinator()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(headerText)
                        .kerbFont(15, relativeTo: .subheadline)
                        .foregroundStyle(Palette.ink)
                    switch state {
                    case .loading:
                        progressRow(L("Loading…"))
                    case .reading:
                        progressRow(L("Reading collection dates…"))
                    case .failed:
                        recoveryActions(L("Auckland Council's page couldn't load."))
                    case .noDates:
                        recoveryActions(L("No usable collection dates were found for this property."))
                    case .ready:
                        EmptyView()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background { LinenGround() }

                AucklandCollectionWebView(session: session,
                                          searchAddress: AucklandCollectionSearchAddress.text(for: address),
                                          onStateChange: { state = $0 }, onProposal: onProposal)
                    .id(ObjectIdentifier(session))
            }
            .navigationTitle(CouncilDirectory.auckland.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) {
                        session.stop()
                        onCancel()
                    }
                }
            }
        }
        .tint(Palette.accent)
    }

    private var headerText: String {
        if case .ready(addressPrefilled: true) = state {
            return L("Check the address and choose your property on Auckland Council's website.")
        }
        return L("Find your address and choose your property on Auckland Council's website.")
    }

    private func progressRow(_ title: String) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .accessibilityHidden(true)
            Text(title)
        }
    }

    private func recoveryActions(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .kerbFont(15, relativeTo: .subheadline)
                .foregroundStyle(Palette.attention)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { recoveryButtons }
                VStack(alignment: .leading, spacing: 8) { recoveryButtons }
            }
            .buttonStyle(.glass)
        }
    }

    @ViewBuilder
    private var recoveryButtons: some View {
        Button(L("Set up manually")) {
            session.stop()
            onManual()
        }
        Button(L("Try again")) {
            session.stop()
            state = .loading
            session = AucklandCollectionWebView.Coordinator()
        }
    }
}

enum AucklandCollectionSearchAddress {
    static func text(for address: String?) -> String {
        let local = (address ?? "").replacingOccurrences(
            of: #"(?:^|[,\s]+)New Zealand\s*$"#, with: "", options: [.caseInsensitive, .regularExpression]
        )
        var parts = local.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if parts.count > 1, let locality = parts.last {
            let name = locality.replacingOccurrences(of: #"\s+[0-9]{4}$"#, with: "", options: .regularExpression)
            if name.caseInsensitiveCompare("Auckland") == .orderedSame ||
                (parts.count > 2 && name != locality && name.rangeOfCharacter(from: .decimalDigits) == nil) {
                parts.removeLast()
            } else {
                parts[parts.count - 1] = name
            }
        }
        return parts.joined(separator: ", ")
    }
}

private enum CouncilPageState {
    case loading, reading, failed, noDates
    case ready(addressPrefilled: Bool)
}

private struct AucklandCollectionWebView: UIViewRepresentable {
    let session: Coordinator
    let searchAddress: String
    let onStateChange: (CouncilPageState) -> Void
    let onProposal: (AucklandCollectionDateParser.Proposal) -> Void

    func makeCoordinator() -> Coordinator {
        session
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        let coordinator = context.coordinator
        coordinator.setCallbacks(onStateChange: onStateChange, onProposal: onProposal)
        coordinator.begin(in: webView, searchAddress: searchAddress)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.setCallbacks(onStateChange: onStateChange, onProposal: onProposal)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.stop()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var searchAddress = ""
        private var onStateChange: ((CouncilPageState) -> Void)?
        private var onProposal: ((AucklandCollectionDateParser.Proposal) -> Void)?
        private var navigation: WKNavigation?
        private var urlObservation: NSKeyValueObservation?
        private var pageURL: URL?
        private var pageTask: Task<Void, Never>?
        private var poll = AucklandCollectionPoll()
        private var readInFlight = false
        private var active = true

        func setCallbacks(onStateChange: @escaping (CouncilPageState) -> Void,
                          onProposal: @escaping (AucklandCollectionDateParser.Proposal) -> Void) {
            guard active else { return }
            self.onStateChange = onStateChange
            self.onProposal = onProposal
        }

        func begin(in webView: WKWebView, searchAddress: String) {
            guard active else { return }
            self.searchAddress = searchAddress
            webView.navigationDelegate = self
            webView.uiDelegate = self
            urlObservation = webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                // WebKit changes this UI property on the main thread. Cancel before a late read can deliver.
                MainActor.assumeIsolated {
                    self?.pageChanged(in: webView)
                }
            }
            navigation = webView.load(URLRequest(url: CouncilDirectory.auckland.collectionDayURL))
        }

        func stop() {
            active = false
            urlObservation?.invalidate()
            urlObservation = nil
            navigation = nil
            cancelPageWork()
            onStateChange = nil
            onProposal = nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.targetFrame?.isMainFrame == false { return .allow }
            guard active, let url = action.request.url, AucklandCollectionNavigation.route(for: url) != .other else { return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            // Keep council links opened in a new window in the same visible session.
            if active, action.targetFrame == nil, action.sourceFrame.isMainFrame,
               let url = action.request.url, AucklandCollectionNavigation.route(for: url) != .other {
                webView.load(action.request)
            }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            guard response.isForMainFrame else { return .allow }
            guard active, let url = response.response.url,
                  AucklandCollectionNavigation.route(for: url) != .other else { return .cancel }
            let statusCode = (response.response as? HTTPURLResponse)?.statusCode ?? 200
            if !response.canShowMIMEType || statusCode >= 400 {
                showLoadFailure(in: webView)
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            guard active else { return }
            cancelPageWork()
            pageURL = nil
            self.navigation = navigation
            onStateChange?(.loading)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let navigation, self.navigation === navigation else { return }
            self.navigation = nil
            pageChanged(in: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            fail(navigation, in: webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            fail(navigation, in: webView, error: error)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            showLoadFailure(in: webView)
        }

        private func fail(_ navigation: WKNavigation?, in webView: WKWebView, error: Error) {
            guard let navigation, self.navigation === navigation else { return }
            if (error as NSError).code == NSURLErrorCancelled {
                self.navigation = nil
                pageChanged(in: webView)
            } else {
                showLoadFailure(in: webView)
            }
        }

        private func showLoadFailure(in webView: WKWebView) {
            guard active else { return }
            self.navigation = nil
            pageURL = webView.url.map(AucklandCollectionNavigation.withoutFragment)
            cancelPageWork()
            onStateChange?(.failed)
        }

        private func pageChanged(in webView: WKWebView) {
            // A hard load waits for the new document. Client-side navigation only changes the URL.
            guard active, navigation == nil else { return }
            let url = webView.url.map(AucklandCollectionNavigation.withoutFragment)
            guard pageURL != url else { return }
            cancelPageWork()
            pageURL = url
            guard let url else { return }
            switch AucklandCollectionNavigation.route(for: url) {
            case .property:
                onStateChange?(.reading)
                startReading(url, in: webView)
            case .search:
                onStateChange?(.ready(addressPrefilled: false))
                startPrefill(url, in: webView)
            case .council:
                onStateChange?(.ready(addressPrefilled: false))
            case .other:
                onStateChange?(.failed)
            }
        }

        private func cancelPageWork() {
            pageTask?.cancel()
            pageTask = nil
            poll.cancel()
            readInFlight = false
        }

        private func isCurrent(_ url: URL, in webView: WKWebView) -> Bool {
            active && pageURL == url && webView.url.map(AucklandCollectionNavigation.withoutFragment) == url
        }

        private func startReading(_ url: URL, in webView: WKWebView) {
            let generation = poll.begin()
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(15)
            pageTask = Task { [weak self, weak webView] in
                while !Task.isCancelled {
                    guard let self, let webView, self.isCurrent(url, in: webView) else { return }
                    let now = clock.now
                    if now >= deadline {
                        self.received(nil, generation: generation, timedOut: true)
                        return
                    }
                    if !self.readInFlight {
                        self.readInFlight = true
                        webView.callAsyncJavaScript(Self.readItems, arguments: ["pageURL": url.absoluteString],
                                                    in: nil, in: .defaultClient) { [weak self, weak webView] result in
                            guard let self, let webView, self.isCurrent(url, in: webView) else { return }
                            let page = ((try? result.get()) as? String).flatMap {
                                try? JSONDecoder().decode(AucklandCollectionDateParser.Page.self, from: Data($0.utf8))
                            }
                            self.received(page, generation: generation, timedOut: clock.now >= deadline)
                        }
                    }
                    try? await clock.sleep(until: min(now + .milliseconds(500), deadline))
                }
            }
        }

        private func received(_ page: AucklandCollectionDateParser.Page?, generation: UInt64, timedOut: Bool) {
            let proposal = page.flatMap { AucklandCollectionDateParser.proposal(from: $0, now: Date()) }
            switch poll.receive(page: page, proposal: proposal, generation: generation, timedOut: timedOut) {
            case .wait:
                readInFlight = false
            case .accept(let proposal):
                let deliver = onProposal
                stop()
                deliver?(proposal)
            case .noDates:
                cancelPageWork()
                onStateChange?(.noDates)
            case .stale:
                break
            }
        }

        private func startPrefill(_ url: URL, in webView: WKWebView) {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(10)
            pageTask = Task { [weak self, weak webView, searchAddress] in
                var revealed = false
                while !Task.isCancelled && clock.now < deadline {
                    guard let webView, self?.isCurrent(url, in: webView) == true else { return }
                    let field = (try? await webView.callAsyncJavaScript(Self.inspectAddressBox, arguments: [
                        "pageURL": url.absoluteString, "revealOnFind": !revealed
                    ], in: nil, contentWorld: .defaultClient)) as? String
                    guard !Task.isCancelled, let self, self.isCurrent(url, in: webView) else { return }
                    if field == "occupied" { return }
                    if field == "empty" {
                        revealed = true
                        guard !searchAddress.isEmpty, clock.now < deadline else { return }

                        // Fill after React attaches its value tracker so it sees the input event as a change.
                        let ready = try? await webView.callAsyncJavaScript(Self.addressBoxReady, arguments: [:],
                                                                         in: nil, contentWorld: .page)
                        guard !Task.isCancelled, self.isCurrent(url, in: webView), clock.now < deadline else { return }
                        if (ready as? Bool) == true {
                            let result = try? await webView.callAsyncJavaScript(Self.fillAddress, arguments: [
                                "pageURL": url.absoluteString, "searchAddress": searchAddress
                            ], in: nil, contentWorld: .defaultClient)
                            if !Task.isCancelled, self.isCurrent(url, in: webView), (result as? String) == "prefilled" {
                                self.onStateChange?(.ready(addressPrefilled: true))
                            }
                            return
                        }
                    }
                    try? await clock.sleep(for: .milliseconds(250))
                }
            }
        }

        private static let inspectAddressBox = """
        if (location.href.split("#", 1)[0] !== pageURL) return null;
        const input = document.querySelector("input#address-lookup");
        if (!input) return null;
        if (revealOnFind) {
            const anchor = input.labels?.[0] ?? input;
            scrollTo({ top: anchor.getBoundingClientRect().top + scrollY - 16, behavior: "instant" });
        }
        return input.value ? "occupied" : "empty";
        """

        private static let addressBoxReady = """
        const input = document.querySelector("input#address-lookup");
        return !!input && Object.keys(input).some(key => key.startsWith("__reactProps$"));
        """

        private static let fillAddress = """
        if (location.href.split("#", 1)[0] !== pageURL) return false;
        const input = document.querySelector("input#address-lookup");
        if (!input) return false;
        if (!input.value && searchAddress) {
            const setValue = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value")?.set;
            if (setValue) {
                setValue.call(input, searchAddress);
                // The council's change handler focuses the field. A timer lets WebKit's user gesture
                // expire before that focus runs, so iOS keeps the keyboard down.
                await new Promise(resolve => setTimeout(resolve, 0));
                if (input.isConnected && input.value === searchAddress) {
                    input.dispatchEvent(new Event("input", { bubbles: true }));
                    const anchor = input.labels?.[0] ?? input;
                    scrollTo({ top: anchor.getBoundingClientRect().top + scrollY - 16, behavior: "instant" });
                    return "prefilled";
                }
            }
        }
        return true;
        """

        private static let readItems = """
        if (location.href.split("#", 1)[0] !== pageURL) return null;
        const card = Array.from(document.querySelectorAll("div.acpl-schedule-card")).find(card =>
            card.querySelector("h4.card-title")?.textContent?.includes("Household collection")
        );
        if (!card) return null;

        const body = Array.from(card.querySelectorAll(".card-body p.mb-0.lead"), row => ({
            iconClasses: row.querySelector("i.acpl-icon")?.getAttribute("class") ?? "",
            dateText: row.querySelector("b")?.textContent ?? null
        }));
        const footer = Array.from(card.querySelectorAll(".card-footer span.acpl-icon-with-attribute"), marker => {
            let paragraph = marker.nextElementSibling;
            if (paragraph?.tagName === "BR") paragraph = paragraph.nextElementSibling;
            return {
                iconClasses: marker.querySelector("i.acpl-icon")?.getAttribute("class") ?? "",
                paragraphText: paragraph?.tagName === "P" ? paragraph.textContent ?? "" : ""
            };
        });
        return JSON.stringify({ body, footer });
        """
    }
}
