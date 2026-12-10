import Foundation
import OSLog

private let logger = Logger(subsystem: "com.gargantua.core", category: "RemnantScanner")

/// Builds uninstall plans for a single app — test seam for the Smart
/// Uninstaller UI.
public protocol UninstallPlanning: Sendable {
    func plan(for app: AppInfo, includeAppBundle: Bool) -> UninstallPlan
}

/// Builds uninstall plans by expanding remnant rules against one app.
public struct RemnantScanner: UninstallPlanning, Sendable {
    let rules: [RemnantRule]
    let scanRoots: [URL]
    let expander: PathExpander
    let receiptExpander: PackageReceiptExpander?
    let receiptBuilder: ReceiptRemnantBuilder?
    let spotlightRulesReader: (any SpotlightRulesReading)?
    /// Decides whether a `-setapp` app's suffix-stripped sibling is still
    /// installed. `nil` disables the sibling pass.
    let siblingAppResolver: (any InstalledAppResolving)?
    let observer: (any ScanProgressObserving)?

    public init(
        rules: [RemnantRule],
        scanRoots: [URL] = PathExpander.defaultScanRoots(),
        expander: PathExpander = PathExpander(),
        receiptExpander: PackageReceiptExpander? = nil,
        receiptBuilder: ReceiptRemnantBuilder? = nil,
        spotlightRulesReader: (any SpotlightRulesReading)? = nil,
        siblingAppResolver: (any InstalledAppResolving)? = nil,
        observer: (any ScanProgressObserving)? = nil
    ) {
        self.rules = rules
        self.scanRoots = scanRoots
        self.expander = expander
        self.receiptExpander = receiptExpander
        self.receiptBuilder = receiptBuilder
        self.spotlightRulesReader = spotlightRulesReader
        self.siblingAppResolver = siblingAppResolver
        self.observer = observer
    }

    /// Build a scanner against the bundled `uninstall_rules` directory.
    public static func loadDefaults(
        scanRoots: [URL]? = nil,
        observer: (any ScanProgressObserving)? = nil
    ) throws -> RemnantScanner {
        guard let url = Bundle.gargantuaCoreResources.url(forResource: "uninstall_rules", withExtension: nil) else {
            throw RemnantScannerError.rulesDirectoryNotFound
        }

        let loader = RemnantRuleLoader()
        let load = try loader.loadRules(from: url)
        for error in load.errors {
            logger.warning("Remnant rule parse error: \(error.localizedDescription, privacy: .public)")
        }

        var rules = load.rules
        let userLoad = (try? loader.loadRules(from: UserRuleDirectory.directory(for: .uninstall)))
            ?? RemnantRuleLoadResult(rules: [], errors: [], filesLoaded: 0)
        for error in userLoad.errors {
            logger.warning("User remnant rule parse error: \(error.localizedDescription, privacy: .public)")
        }
        if !userLoad.rules.isEmpty {
            let merged = UserRuleSanitizer.merge(
                bundled: rules,
                user: userLoad.rules,
                sanitizing: UserRuleSanitizer.sanitize
            )
            rules = merged.rules
            for id in merged.droppedIDs {
                logger.warning("User uninstall rule '\(id, privacy: .public)' ignored — id collides with a bundled rule.")
            }
        }

        return RemnantScanner(
            rules: rules,
            scanRoots: scanRoots ?? PathExpander.defaultScanRoots(),
            spotlightRulesReader: CFPreferencesSpotlightRulesStore(),
            siblingAppResolver: WorkspaceInstalledAppResolver(),
            observer: observer
        )
    }

    /// Return a copy with a progress observer attached. Useful when the
    /// scanner is built once (e.g. `loadDefaults`) and later wired to a
    /// view-model-owned stream.
    public func withObserver(_ observer: any ScanProgressObserving) -> RemnantScanner {
        RemnantScanner(
            rules: rules,
            scanRoots: scanRoots,
            expander: expander,
            receiptExpander: receiptExpander,
            receiptBuilder: receiptBuilder,
            spotlightRulesReader: spotlightRulesReader,
            siblingAppResolver: siblingAppResolver,
            observer: observer
        )
    }

    /// Scan the filesystem for remnants owned by `app`.
    public func plan(for app: AppInfo, includeAppBundle: Bool = true) -> UninstallPlan {
        let applicable = rules
            .enumerated()
            .filter { _, rule in
                Self.ruleApplies(rule, to: app)
            }
            .sorted { lhs, rhs in
                let lhsPriority = Self.rulePriority(lhs.element)
                let rhsPriority = Self.rulePriority(rhs.element)
                if lhsPriority != rhsPriority { return lhsPriority < rhsPriority }
                return lhs.offset < rhs.offset
            }
            .map(\.element)

        var remnants: [RemnantItem] = []
        var seenPaths: Set<String> = []

        for rule in applicable {
            let evaluation = evaluate(rule: rule, app: app)
            var found = evaluation.items
            if let reference = app.editorExtension {
                found = Self.applySharedDataGuard(to: found, rule: rule, reference: reference)
            }
            for item in found
                where seenPaths.insert(item.path).inserted {
                remnants.append(item)
                observer?.didEmit(ScanProgressEvent(
                    path: item.path,
                    outcome: .match,
                    bytes: item.size
                ))
            }
            if rule.tags.contains("app_pack") || Self.isScopedExtensionRule(rule) {
                seenPaths.formUnion(evaluation.reservedPaths)
            }
        }

        if !app.isEditorExtension {
            appendSetappSiblingRemnants(into: &remnants, seenPaths: &seenPaths, for: app)
            appendReceiptEvidence(into: &remnants, seenPaths: &seenPaths, for: app)
            appendSpotlightRuleEvidence(into: &remnants, for: app)
        }

        let bundle = includeAppBundle ? Self.makeAppBundleItem(for: app) : nil
        if let bundle {
            observer?.didEmit(ScanProgressEvent(
                path: bundle.path,
                outcome: .match,
                bytes: bundle.size
            ))
        }
        return UninstallPlan(
            app: app,
            appBundle: bundle?.recordingScanTimeAncestry(),
            remnants: remnants.map { $0.recordingScanTimeAncestry() }
        )
    }
}
