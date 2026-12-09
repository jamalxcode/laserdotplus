import Foundation
@testable import LaserdotKit
import XCTest

/// The choice row's rules, in seconds rather than through the whole app
/// (the owner hit each of these on the real screen first).
final class RefineLogicTests: XCTestCase {
    private func opt(_ token: String, selected: Bool = false) -> RefineOption {
        RefineOption(token: token, label: token, key: nil, count: 3, selected: selected)
    }

    func testChoosingAddsSwitchesAndRemoves() {
        let res = RefineGroup(id: "resolution", options: [opt("res:4k"), opt("res:1440p"), opt("res:1080p")])
        // "mov" → 1440p: added.
        XCTAssertEqual(RefineLogic.applying(opt("res:1440p"), in: res, to: "mov"), "res:1440p mov")
        // With 1440p chosen, 4K takes its place (a video has one resolution).
        let chosen = RefineGroup(id: "resolution", options: [opt("res:4k"), opt("res:1440p", selected: true)])
        XCTAssertEqual(RefineLogic.applying(opt("res:4k"), in: chosen, to: "mov res:1440p a.count:>=1"),
                       "res:4k mov a.count:>=1")
        // Clicking the chosen one takes it out, tidying spaces.
        XCTAssertEqual(RefineLogic.applying(opt("res:1440p", selected: true), in: chosen, to: "mov  res:1440p a.count:>=1"),
                       "mov a.count:>=1")
        // A choice from another group is added alongside.
        XCTAssertEqual(RefineLogic.applying(opt("orientation:portrait"), in: nil, to: "mov res:1440p"),
                       "orientation:portrait mov res:1440p")
        // On an empty query the token alone.
        XCTAssertEqual(RefineLogic.applying(opt("ext:pdf"), in: nil, to: "  "), "ext:pdf")
    }

    func testRemovingHandlesQuotedTokensAndCase() {
        XCTAssertEqual(RefineLogic.removing(#"camera:"canon eos r5""#, from: #"trip camera:"canon eos r5" gps:true"#),
                       "trip gps:true")
        XCTAssertEqual(RefineLogic.removing("RES:4K", from: "mov RES:4K"), "mov")
        XCTAssertEqual(RefineLogic.removing("res:8k", from: "mov res:4k"), "mov res:4k", "absent: unchanged")
    }

    func testChoicesDecodeFromTheDaemonWithAndWithoutSelected() throws {
        let json = #"[{"id":"resolution","options":[{"token":"res:4k","label":"4K","count":3},{"token":"res:1080p","label":"1080p","count":0,"selected":true}]}]"#
        let groups = try JSONDecoder().decode([RefineGroup].self, from: Data(json.utf8))
        XCTAssertFalse(groups[0].options[0].isSelected)
        XCTAssertTrue(groups[0].options[1].isSelected)
        XCTAssertNil(groups[0].options[0].key)
    }

    // Clicking a left-out ("-") choice brings it back.
    func testBringingALeftOutChoiceBack() throws {
        let out = RefineOption(token: "-ext:pdf", label: "PDF", key: nil, count: 0, selected: true, excluded: true)
        XCTAssertEqual(RefineLogic.applying(out, in: nil, to: "report -ext:pdf"), "report")
        let json = #"[{"id":"type","options":[{"token":"-ext:pdf","label":"PDF","count":0,"selected":true,"excluded":true}]}]"#
        let decoded = try JSONDecoder().decode([RefineGroup].self, from: Data(json.utf8))
        XCTAssertTrue(decoded[0].options[0].isExcluded)
    }

    /// What can be chosen leads: live values first in a group, live groups
    /// first in a family, families with nothing to choose last.
    func testTechnicalGroupsWaitUnderMoreChoices() {
        func o(_ t: String) -> RefineOption { RefineOption(token: t, label: t, key: nil, count: 2) }
        let groups = [RefineGroup(id: "kind", family: "what", options: [o("kind:video")]),
                      RefineGroup(id: "software", family: "doc", options: [o("software:x"), o("software:y")])]
        let calm = RefineLogic.compact(groups, expanded: false)
        XCTAssertEqual(calm.shown.map(\.id), ["kind"])
        XCTAssertEqual(calm.hidden, 2)
        XCTAssertEqual(RefineLogic.compact(groups, expanded: true).shown.count, 2)
    }

    func testArrangedPutsWhatCanBeChosenFirst() {
        func o(_ t: String, _ n: UInt64) -> RefineOption { RefineOption(token: t, label: t, key: nil, count: n) }
        let groups = [
            RefineGroup(id: "kind", family: "what", options: [o("video", 0), o("image", 5), o("doc", 2)]),
            RefineGroup(id: "camera", family: "photo", options: [o("canon", 0)]),
            RefineGroup(id: "size", family: "file", options: [o("small", 0)]),
            RefineGroup(id: "modified", family: "file", options: [o("today", 1)]),
        ]
        let a = RefineLogic.arranged(groups)
        XCTAssertEqual(a.map(\.id), ["kind", "modified", "size", "camera"])
        XCTAssertEqual(a[0].options.map(\.token), ["image", "doc", "video"])
    }
}

final class ChoiceBandsTests: XCTestCase {
    /// Consecutive groups of one family share a band; families keep the
    /// daemon's top-down order.
    func testGroupsFormBandsByFamily() {
        let o = RefineOption(token: "x", label: "x", key: nil, count: 1)
        let groups = [
            RefineGroup(id: "drive", family: "where", options: [o]),
            RefineGroup(id: "folder", family: "where", options: [o]),
            RefineGroup(id: "kind", family: "what", options: [o]),
            RefineGroup(id: "size", family: "file", options: [o]),
            RefineGroup(id: "modified", family: "file", options: [o]),
            RefineGroup(id: "resolution", family: "picture", options: [o]),
        ]
        let bands = RefineLogic.bands(groups)
        XCTAssertEqual(bands.map(\.family), ["where", "what", "file", "picture"])
        XCTAssertEqual(bands[0].groups.map(\.id), ["drive", "folder"])
        XCTAssertEqual(bands[2].groups.map(\.id), ["size", "modified"])
    }

    /// The calm view: nothing that gives no results, four values a group
    /// (the biggest, in their usual order), four bands; More shows it all.
    func testCompactHidesWhatDoesNotApplyAndCountsIt() {
        func o(_ t: String, _ n: UInt64) -> RefineOption { RefineOption(token: t, label: t, key: nil, count: n) }
        let groups = [
            RefineGroup(id: "folder", family: "where", options: [o("a", 5), o("b", 0)]),
            RefineGroup(id: "kind", family: "what", options: [o("k", 3)]),
            RefineGroup(id: "size", family: "file", options: [o("s", 2)]),
            RefineGroup(id: "resolution", family: "picture",
                        options: [o("8k", 1), o("4k", 9), o("1440p", 2), o("1080p", 20), o("720p", 7), o("sd", 3)]),
            RefineGroup(id: "sound", family: "time", options: [o("with", 4), o("none", 1)]),
        ]
        let (shown, hidden) = RefineLogic.compact(groups, expanded: false)
        XCTAssertEqual(shown.map(\.id), ["folder", "kind", "size", "resolution"], "four bands")
        XCTAssertEqual(shown[0].options.map(\.token), ["a"], "no result: hidden")
        XCTAssertEqual(shown[3].options.map(\.token), ["4k", "1080p", "720p", "sd"], "the biggest four, in order")
        XCTAssertEqual(hidden, 1 + 2 + 2, "zero, two resolutions, the sound band")
        let all = RefineLogic.compact(groups, expanded: true)
        XCTAssertEqual(all.shown, groups)
        XCTAssertEqual(all.hidden, 0)
    }
}
