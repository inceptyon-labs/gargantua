import Foundation
import Testing
@testable import GargantuaCore

@Suite("RemnantScanner editor extensions")
struct RemnantScannerEditorExtensionTests {

    private func reference(
        _ fixture: FixtureTree,
        id: String = "pub.name",
        shared: Bool = false,
        others: Set<String> = [],
        complete: Bool = true
    ) -> EditorExtensionReference {
        EditorExtensionReference(
            editorID: "code", editorName: "VS Code", extensionID: id, publisher: "pub", version: "1.0.0",
            userDataDirectory: fixture.root.appendingPathComponent("data").path,
            extensionsDirectory: fixture.root.appendingPathComponent("ext").path,
            editorAppPath: nil, cliName: nil, profileNames: [],
            sharedWithOtherInstalls: shared, otherRegisteredExtensionIDs: others,
            inventoryComplete: complete
        )
    }

    private func extensionApp(_ fixture: FixtureTree, ref: EditorExtensionReference, bundlePath: String = "") -> AppInfo {
        AppInfo(bundleID: "editor-extension:code:\(ref.extensionID)", name: "Name", bundlePath: bundlePath, editorExtension: ref)
    }

    private func rule(
        _ id: String,
        templates: [String],
        tags: [String] = ["extension_pack"],
        extensionIDs: [String] = [],
        safety: SafetyLevel = .review
    ) -> RemnantRule {
        RemnantRule(
            id: id, name: id, category: .supportFiles, pathTemplates: templates, safety: safety,
            confidence: 80, explanation: "Because.", source: SourceAttribution(name: "Editor extension"),
            appliesTo: extensionIDs.isEmpty ? nil : AppScope(extensionIDs: extensionIDs), tags: tags
        )
    }

    private func scanner(_ fixture: FixtureTree, _ rules: [RemnantRule]) -> RemnantScanner {
        RemnantScanner(rules: rules, scanRoots: [fixture.root])
    }

    @Test("extension tokens expand only for extension items")
    func tokensOnlyForExtensions() throws {
        let fixture = try FixtureTree()
        try fixture.makeFile("data/User/globalStorage/pub.name/state.json")
        let generic = rule("ext_global", templates: ["{editorUserData}/User/globalStorage/{extensionID}"])
        let ref = reference(fixture)
        let plan = scanner(fixture, [generic]).plan(for: extensionApp(fixture, ref: ref))
        #expect(plan.remnants.map(\.ruleID) == ["ext_global"])

        let appPlan = scanner(fixture, [generic]).plan(for: chromeApp(), includeAppBundle: false)
        #expect(appPlan.remnants.isEmpty)
        #expect(RemnantScanner.expandAll(template: "{editorUserData}/x", for: chromeApp()).isEmpty)
        #expect(RemnantScanner.expandAll(template: "~/Library/{appName}", for: extensionApp(fixture, ref: ref)).isEmpty)
        #expect(RemnantScanner.expandAll(template: "{editorExtensionsDir}/{extensionID}", for: extensionApp(fixture, ref: ref))
            == ["\(ref.extensionsDirectory)/pub.name"])
    }

    @Test("an app-generic rule does not match an extension item")
    func appRuleIgnored() throws {
        let fixture = try FixtureTree()
        let support = try fixture.makeDir("Library/Application Support/Name")
        try fixture.makeFile("Library/Application Support/Name/a.txt")
        let appRule = rule("app_generic", templates: [support.path], tags: ["generic"])
        let plan = scanner(fixture, [appRule]).plan(for: extensionApp(fixture, ref: reference(fixture)))
        #expect(plan.remnants.isEmpty)
    }

    @Test("extension_ids scopes a rule to its ids")
    func idScoping() throws {
        let fixture = try FixtureTree()
        let target = try fixture.makeDir("home/.tool")
        try fixture.makeFile("home/.tool/a.txt")
        let scoped = rule("scoped", templates: [target.path], extensionIDs: ["pub.x"])
        let hit = scanner(fixture, [scoped]).plan(for: extensionApp(fixture, ref: reference(fixture, id: "pub.x")))
        let miss = scanner(fixture, [scoped]).plan(for: extensionApp(fixture, ref: reference(fixture, id: "pub.y")))
        #expect(hit.remnants.map(\.ruleID) == ["scoped"])
        #expect(miss.remnants.isEmpty)
    }

    @Test("shared-data guard protects external paths only when still used elsewhere")
    func sharedDataGuard() throws {
        let fixture = try FixtureTree()
        let external = try fixture.makeDir("home/.tool")
        try fixture.makeFile("home/.tool/a.txt")
        try fixture.makeFile("data/User/globalStorage/pub.x/s.json")
        let outside = rule("outside", templates: [external.path], extensionIDs: ["pub.x", "pub.sibling"])
        let inside = rule("inside", templates: ["{editorUserData}/User/globalStorage/{extensionID}"])

        func safeties(_ ref: EditorExtensionReference) -> [String: SafetyLevel] {
            let plan = scanner(fixture, [outside, inside]).plan(for: extensionApp(fixture, ref: ref), includeAppBundle: false)
            return Dictionary(uniqueKeysWithValues: plan.remnants.map { ($0.ruleID, $0.safety) })
        }

        let shared = safeties(reference(fixture, id: "pub.x", shared: true))
        #expect(shared["outside"] == .protected_)
        #expect(shared["inside"] == .review)

        let sibling = safeties(reference(fixture, id: "pub.x", others: ["pub.sibling"]))
        #expect(sibling["outside"] == .protected_)

        let neither = safeties(reference(fixture, id: "pub.x", others: ["pub.unrelated"]))
        #expect(neither["outside"] == .review)

        let plan = scanner(fixture, [outside]).plan(for: extensionApp(fixture, ref: reference(fixture, id: "pub.x", shared: true)))
        let guarded = try #require(plan.remnants.first)
        #expect(guarded.tags.contains("shared_data_guard"))
        #expect(guarded.explanation.hasSuffix("Kept: another installed extension or editor still uses this data."))
    }

    @Test("main item is the extension folder; remnants-only has none")
    func mainItem() throws {
        let fixture = try FixtureTree()
        let folder = try fixture.makeDir("ext/pub.name-1.0.0")
        try fixture.makeFile("ext/pub.name-1.0.0/main.js")
        try fixture.makeFile("data/User/globalStorage/pub.name/s.json")
        let ref = reference(fixture)
        let generic = rule("ext_global", templates: ["{editorUserData}/User/globalStorage/{extensionID}"])

        let installed = scanner(fixture, [generic]).plan(for: extensionApp(fixture, ref: ref, bundlePath: folder.path))
        let main = try #require(installed.appBundle)
        #expect(main.ruleID == "extension_folder")
        #expect(main.explanation == "Extension folder selected for uninstall.")
        #expect(main.safety == .review)
        #expect(main.category == .other)

        let remnantsOnly = scanner(fixture, [generic]).plan(for: extensionApp(fixture, ref: ref))
        #expect(remnantsOnly.appBundle == nil)
        #expect(remnantsOnly.remnants.count == 1)
    }

    @Test("parser reads and lowercases applies_to.extension_ids")
    func parserExtensionIDs() throws {
        let yaml = """
        remnant_rules:
          - id: r
            name: R
            category: caches
            path_templates: ["~/x"]
            confidence: 90
            explanation: E
            source: {name: S}
            applies_to:
              extension_ids: [Pub.Name, other.EXT]
            tags: [extension_pack]
        """
        let rule = try #require(RemnantRuleParser().parse(yaml: yaml).rules.first)
        #expect(rule.appliesTo?.extensionIDs == ["pub.name", "other.ext"])
    }

    @Test("bundled rules include the extension packs")
    func bundledRules() throws {
        let url = try #require(Bundle.module.url(forResource: "uninstall_rules", withExtension: nil))
        let ids = Set(try RemnantRuleLoader().loadRules(from: url).rules.map(\.id))
        #expect(ids.isSuperset(of: ["ext_global_storage", "amazon_q_language_servers", "cline_family_data"]))
    }

    @Test("shared-data guard protects external paths when the inventory is incomplete")
    func incompleteInventoryGuard() throws {
        let fixture = try FixtureTree()
        let external = try fixture.makeDir("home/.tool")
        try fixture.makeFile("home/.tool/a.txt")
        let outside = rule("outside", templates: [external.path], extensionIDs: ["pub.x"])
        let ref = reference(fixture, id: "pub.x", complete: false)
        let plan = scanner(fixture, [outside]).plan(for: extensionApp(fixture, ref: ref), includeAppBundle: false)
        let item = try #require(plan.remnants.first)
        #expect(item.safety == .protected_)
        #expect(item.explanation.contains("couldn't read every editor's extension list"))
    }

    @Test("a rule with extension_ids but no extension_pack tag never applies to an app")
    func untaggedExtensionRuleNotForApps() throws {
        let fixture = try FixtureTree()
        let support = try fixture.makeDir("Library/Application Support/Chrome")
        try fixture.makeFile("Library/Application Support/Chrome/a.txt")
        let scoped = rule("scoped", templates: [support.path], tags: ["generic"], extensionIDs: ["pub.x"])
        #expect(!(scoped.appliesTo?.matches(bundleID: chromeApp().bundleID) ?? true))
        let plan = scanner(fixture, [scoped]).plan(for: chromeApp(), includeAppBundle: false)
        #expect(plan.remnants.isEmpty)
    }

    @Test("invalid extension ids expand to nothing")
    func invalidIDsExpandNothing() throws {
        let fixture = try FixtureTree()
        for id in ["*.*", "-x.y", "a..b", "pub/x.y"] {
            let ref = reference(fixture, id: id)
            #expect(RemnantScanner.expandAll(template: "{editorUserData}/{extensionID}", for: extensionApp(fixture, ref: ref)).isEmpty)
        }
    }

    @Test("cached VSIX template does not match a longer extension id")
    func cachedVSIXPattern() throws {
        let fixture = try FixtureTree()
        try fixture.makeFile("data/CachedExtensionVSIXs/ms-vscode.cpptools-1.2.3")
        try fixture.makeFile("data/CachedExtensionVSIXs/ms-vscode.cpptools-themes-2.0.0")
        let cached = rule("cached", templates: ["{editorUserData}/CachedExtensionVSIXs/{extensionID}-[0-9]*"])
        let ref = reference(fixture, id: "ms-vscode.cpptools")
        let plan = scanner(fixture, [cached]).plan(for: extensionApp(fixture, ref: ref), includeAppBundle: false)
        #expect(plan.remnants.map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["ms-vscode.cpptools-1.2.3"])
    }

    @Test("a shared extensions dir plans leftovers from every member's userData dir and keeps them out of the guard")
    func groupedUserData() throws {
        let fixture = try FixtureTree()
        try fixture.makeFile("data/User/globalStorage/pub.name/a.json")
        try fixture.makeFile("data2/User/globalStorage/pub.name/b.json")
        let base = reference(fixture, shared: true, others: ["pub.other"])
        let ref = EditorExtensionReference(
            editorID: base.editorID, editorName: base.editorName, extensionID: base.extensionID, publisher: "pub",
            version: "1.0.0", userDataDirectory: base.userDataDirectory, extensionsDirectory: base.extensionsDirectory,
            editorAppPath: nil, cliName: nil, profileNames: [], sharedWithOtherInstalls: true,
            otherRegisteredExtensionIDs: ["pub.other"],
            additionalUserDataDirectories: [fixture.root.appendingPathComponent("data2").path, "relative/dir", "/x/../y"]
        )
        let generic = rule("ext_global", templates: ["{editorUserData}/User/globalStorage/{extensionID}"])
        let plan = scanner(fixture, [generic]).plan(for: extensionApp(fixture, ref: ref))
        #expect(plan.remnants.count == 2)
        #expect(plan.remnants.allSatisfy { $0.safety == .review })
    }
}
