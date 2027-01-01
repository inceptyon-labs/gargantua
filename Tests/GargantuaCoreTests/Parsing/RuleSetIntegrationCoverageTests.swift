import Foundation
import Testing
@testable import GargantuaCore

/// Integration tests validating that the shipped cleanup_rules/ cover the
/// expected browser, app, developer, and AI model families.
@Suite("Rule Set Integration: app and developer coverage")
struct RuleSetIntegrationCoverageTests {
    let loader = RuleLoader()

    private var rulesDirectory: URL {
        guard let url = RuleDirectoryResolver.resolve() else {
            fatalError("cleanup_rules not resolvable via RuleDirectoryResolver — SPM resource wiring broken")
        }
        return url
    }

    // MARK: - Category Coverage

    @Test("Browser rules cover shipped browser families")
    func browserCoverage() throws {
        let result = try loader.loadRules(from: rulesDirectory)
        let browserRuleIDs = result.rules.filter { $0.category == "browser_cache" || $0.category == "browser_data" }.map(\.id)

        let expectedPrefixes = [
            "arc",
            "brave",
            "chrome",
            "chromium",
            "comet",
            "dia",
            "edge",
            "firefox",
            "helium",
            "opera",
            "orion",
            "safari",
            "vivaldi",
            "yandex",
            "zen",
        ]
        for prefix in expectedPrefixes {
            #expect(browserRuleIDs.contains(where: { $0.hasPrefix(prefix) }), "Missing \(prefix) rules")
        }
    }

    @Test("App rules cover shipped app families")
    func appCoverage() throws {
        let result = try loader.loadRules(from: rulesDirectory)
        let appRules = result.rules.filter { $0.category == "app_cache" || $0.category == "app_data" }
        let appRuleIDs = appRules.map(\.id)

        #expect(appRuleIDs.contains(where: { $0.hasPrefix("slack") }), "Missing Slack rules")
        #expect(appRuleIDs.contains(where: { $0.hasPrefix("spotify") }), "Missing Spotify rules")
        #expect(appRuleIDs.contains(where: { $0.hasPrefix("dropbox") }), "Missing Dropbox rules")
        #expect(appRuleIDs.contains("google_drive_cache"), "Missing Google Drive cache rule")
        #expect(appRuleIDs.contains("onedrive_cache"), "Missing OneDrive cache rule")
        #expect(appRuleIDs.contains("microsoft_word_caches"), "Missing Microsoft Word cache rule")
        #expect(appRuleIDs.contains("apple_mail_cache"), "Missing Apple Mail cache rule")
        #expect(appRuleIDs.contains("microsoft_teams_caches"), "Missing Microsoft Teams cache rule")
        #expect(appRuleIDs.contains("vmware_fusion_cache"), "Missing VMware Fusion cache rule")
        #expect(appRuleIDs.contains("figma_cache"), "Missing Figma cache rule")
        #expect(appRuleIDs.contains("game_platform_caches"), "Missing game platform cache rule")
        #expect(appRuleIDs.contains("launcher_automation_caches"), "Missing launcher automation cache rule")
        #expect(appRules.contains(where: { $0.tags.contains("communication") }), "Missing communication app rules")
        #expect(appRules.contains(where: { $0.tags.contains("office") }), "Missing office app rules")
        #expect(appRules.contains(where: { $0.tags.contains("virtualization") }), "Missing virtualization app rules")
        #expect(appRules.contains(where: { $0.tags.contains("creative") }), "Missing creative app rules")
        #expect(appRules.contains(where: { $0.tags.contains("remote_desktop") }), "Missing remote desktop rules")
    }

    @Test("Mole-backed app rules keep user-adjacent data review gated")
    func moleAppRuleSafety() throws {
        let result = try loader.loadRules(from: rulesDirectory)
        let rulesByID = Dictionary(uniqueKeysWithValues: result.rules.map { ($0.id, $0) })

        #expect(rulesByID["google_drive_cache"]?.safety == .safe, "Cloud app caches should be safe")
        #expect(rulesByID["microsoft_word_caches"]?.safety == .safe, "Office cache/temp/log paths should be safe")
        #expect(rulesByID["microsoft_teams_caches"]?.safety == .safe, "Communication cache/log paths should be safe")
        #expect(rulesByID["virtualbox_vm_cache"]?.safety == .review, "VM-adjacent caches should require review")
        #expect(rulesByID["davinci_resolve_cacheclip"]?.safety == .review, "Project-adjacent media cache should require review")
        #expect(rulesByID["game_platform_caches"]?.safety == .review, "Large/offline game caches should require review")
        #expect(
            rulesByID["launcher_automation_caches"]?.paths.contains(where: { $0.localizedCaseInsensitiveContains("clipboard") }) == false,
            "Raycast clipboard history must stay out of cache cleanup"
        )
    }

    @Test("Developer rules cover Mole-backed developer tooling families")
    func developerCoverage() throws {
        let result = try loader.loadRules(from: rulesDirectory)
        let ids = result.rules.map(\.id)

        #expect(ids.contains(where: { $0.hasPrefix("xcode") }), "Missing Xcode rules")
        #expect(ids.contains(where: { $0.hasPrefix("node") || $0 == "npm_cache" }), "Missing Node.js rules")
        #expect(ids.contains(where: { $0.hasPrefix("docker") }), "Missing Docker rules")
        #expect(ids.contains(where: { $0.hasPrefix("homebrew") }), "Missing Homebrew rules")
        #expect(result.rules.contains(where: { $0.tags.contains("python") }), "Missing Python rules")
        #expect(result.rules.contains(where: { $0.tags.contains("rust") }), "Missing Rust rules")
        #expect(result.rules.contains(where: { $0.tags.contains("go") }), "Missing Go rules")
        #expect(result.rules.contains(where: { $0.tags.contains("jvm") }), "Missing JVM rules")
        #expect(result.rules.contains(where: { $0.tags.contains("android") }), "Missing Android rules")
        #expect(result.rules.contains(where: { $0.tags.contains("cloud") }), "Missing cloud CLI rules")
        #expect(result.rules.contains(where: { $0.tags.contains("kubernetes") }), "Missing Kubernetes rules")
        #expect(result.rules.contains(where: { $0.tags.contains("editor") }), "Missing editor rules")
        #expect(result.rules.contains(where: { $0.tags.contains("ai") }), "Missing AI/dev assistant rules")
        #expect(result.rules.contains(where: { $0.tags.contains("ci") }), "Missing CI rules")
        #expect(result.rules.contains(where: { $0.tags.contains("database") }), "Missing database tool rules")
        #expect(result.rules.contains(where: { $0.tags.contains("dotnet") }), "Missing .NET rules")
        #expect(result.rules.contains(where: { $0.tags.contains("php") }), "Missing PHP rules")
        #expect(result.rules.contains(where: { $0.tags.contains("shell") }), "Missing shell rules")
    }

    @Test("Docker's VM disk never ages into safe, because it holds volumes")
    func dockerVMDiskStaysReview() throws {
        let rule = try #require(
            try loader.loadRules(from: rulesDirectory).rules.first { $0.id == "docker_cache" }
        )
        let untouchedForAYear = ScanResult(
            id: "docker_cache-0",
            name: rule.name,
            path: "~/Library/Containers/com.docker.docker/Data/vms",
            size: 1024,
            safety: rule.safety,
            confidence: rule.confidence,
            explanation: rule.explanation,
            source: rule.source,
            lastAccessed: Date().addingTimeInterval(-365 * 86_400),
            category: rule.category
        )

        for profile in [CleanupProfile.developer, .deep, .devPurge] {
            let classified = SafetyClassifier().classify(result: untouchedForAYear, rule: rule, profile: profile)
            #expect(classified.safety == .review, "\(profile.id) rated Docker's VM disk \(classified.safety)")
        }
    }

    @Test("AI Models rules cover known model storage and orphan extension scans")
    func aiModelsCoverage() throws {
        let result = try loader.loadRules(from: rulesDirectory)
        let aiModels = result.rules.filter { $0.category == "ai_models" }
        let ids = Set(aiModels.map(\.id))

        // Ollama is a managed-manifest store handled per-model by
        // OllamaModelScanAdapter, so it must NOT have a whole-folder rule here
        // (that would double-count and allow path-trashing the blob store).
        #expect(!ids.contains("ollama_models"), "Ollama should be covered per-model, not as a whole-folder rule")

        // Known-location rules — the heavyweight flat-file stores.
        #expect(ids.contains(where: { $0.hasPrefix("lm_studio") }), "Missing LM Studio rules")
        #expect(ids.contains("torch_hub_checkpoints"), "Missing PyTorch hub checkpoints rule")
        #expect(ids.contains("comfyui_user_models"), "Missing ComfyUI rule")
        #expect(ids.contains("a1111_user_models"), "Missing A1111 rule")
        #expect(ids.contains("pinokio_workspace"), "Missing Pinokio rule")

        // Orphan-extension rules must declare a min_size to avoid surfacing
        // small files that share the extension but aren't model weights, and
        // must encode the file extension directly in the path (single-walk
        // expansion) rather than via a separate `pattern:` field that would
        // trigger a second uncapped child enumeration.
        let orphanRules = aiModels.filter { $0.id.hasPrefix("orphan_") }
        #expect(!orphanRules.isEmpty, "Missing orphan-extension scan rules")
        for rule in orphanRules {
            #expect(rule.minSize != nil,
                    "Orphan rule '\(rule.id)' must declare min_size")
            #expect(rule.paths.allSatisfy { $0.contains("*.") },
                    "Orphan rule '\(rule.id)' must declare extension globs in `paths` to keep PathExpander caps in effect")
        }

        // Every AI Models rule should be tagged so the UI can identify them.
        for rule in aiModels {
            #expect(rule.tags.contains("ai"),
                    "AI models rule '\(rule.id)' missing 'ai' tag")
        }
    }
}
