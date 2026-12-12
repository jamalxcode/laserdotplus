import Foundation
import LaserdotKit

/// Clean Up's place-wide looks (0.1.39: Worth a Look's reasons together, and
/// the side panel's "space you could free").
extension LibraryModel {
    /// The folders junk is looked for in: the drive's, this Mac's, or all.
    var junkRoots: [String] {
        switch place {
        case .everywhere: return [""]
        case .thisMac: return status?.folders ?? []
        case let .drive(name): return [Place.mount(of: name)]
        }
    }

    /// Look for every Worth a Look reason in this place at once (each list
    /// fills in when it is ready; nothing is read from the files but junk's
    /// folder listing, which comes from the index).
    func lookForAll() {
        worthLookedAt = place
        if junk.phase != .scanning { junk.scan(roots: junkRoots) }
        bigOld.scan(place: dupesScope)
        broken.scan(place: dupesScope)
        unwanted.scan(place: dupesScope)
        odd.scan(place: dupesScope)
    }
}
