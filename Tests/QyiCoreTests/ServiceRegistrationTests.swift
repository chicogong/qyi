import Foundation
import Testing

@Test func defaultShortcutCanDeliverSelectedTextThroughServices() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
    let info = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let services = try #require(info["NSServices"] as? [[String: Any]])
    let automatic = try #require(services.first { $0["NSUserData"] as? String == "automatic" })
    #expect(automatic["NSMessage"] as? String == "translateSelection")
    #expect((automatic["NSKeyEquivalent"] as? [String: String])?["default"] == "E")
    // An explicit empty context makes the service available for ordinary text selections.
    #expect((automatic["NSRequiredContext"] as? [String: String])?.isEmpty == true)
    #expect((automatic["NSSendTypes"] as? [String])?.contains("public.utf8-plain-text") == true)
    #expect(services.filter { $0["NSKeyEquivalent"] != nil }.count == 1)
}
