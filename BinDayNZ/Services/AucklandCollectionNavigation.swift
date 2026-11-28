import Foundation

enum AucklandCollectionNavigation {
    enum Route: Equatable {
        case search, property, council, other
    }

    private static let searchURL = CouncilDirectory.auckland.collectionDayURL
    private static let propertyPrefix = searchURL.deletingPathExtension().path + "/"

    static func withoutFragment(_ url: URL) -> URL {
        guard url.fragment != nil,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        components.fragment = nil
        return components.url ?? url
    }

    static func route(for url: URL) -> Route {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == searchURL.host?.lowercased(),
              url.port == nil || url.port == 443 else { return .other }

        let path = url.path
        if path == searchURL.path { return .search }
        if path.hasPrefix(propertyPrefix), path.hasSuffix(".html") {
            let assessment = path.dropFirst(propertyPrefix.count).dropLast(".html".count)
            if !assessment.isEmpty && assessment.utf8.allSatisfy({ (48...57).contains($0) }) { return .property }
        }
        return .council
    }
}

/// Requires two consecutive usable reads from the same poll before offering dates.
struct AucklandCollectionPoll {
    enum Decision {
        case wait
        case accept(AucklandCollectionDateParser.Proposal)
        case noDates
        case stale
    }

    private var lastGeneration: UInt64 = 0
    private var activeGeneration: UInt64?
    private var previousPage: AucklandCollectionDateParser.Page?

    mutating func begin() -> UInt64 {
        lastGeneration &+= 1
        activeGeneration = lastGeneration
        previousPage = nil
        return lastGeneration
    }

    mutating func cancel() {
        activeGeneration = nil
        previousPage = nil
    }

    mutating func receive(page: AucklandCollectionDateParser.Page?, proposal: AucklandCollectionDateParser.Proposal?,
                          generation: UInt64, timedOut: Bool) -> Decision {
        guard activeGeneration == generation else { return .stale }
        if timedOut {
            cancel()
            return .noDates
        }
        guard let page, let proposal else {
            previousPage = nil
            return .wait
        }
        if page == previousPage {
            cancel()
            return .accept(proposal)
        }
        previousPage = page
        return .wait
    }
}
