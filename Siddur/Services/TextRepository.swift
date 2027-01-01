import Foundation

/// Reads the bundled corpus off the UI actor. Missing text never triggers a network request.
actor TextRepository {
    static let shared = TextRepository()

    struct MissingText: LocalizedError {
        var errorDescription: String? { "This prayer is missing from the app’s offline texts." }
    }

    func text(for ref: String) throws -> PrayerLeafText {
        guard let text = BundledTexts.leaf(for: ref) else { throw MissingText() }
        return text
    }
}
