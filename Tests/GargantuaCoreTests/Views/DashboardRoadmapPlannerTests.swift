import Testing
@testable import GargantuaCore

@Suite("DashboardRoadmapPlanner")
@MainActor
struct DashboardRoadmapPlannerTests {
    @Test("A failed triage reads as failed, not as a clean result")
    func failedTriageIsNotClear() {
        let planner = DashboardRoadmapPlanner(
            alerts: [],
            scanProgress: ScanProgress(),
            isTriageRunning: false,
            hasRunTriageScan: true,
            triageIsStale: false,
            triageAgeLabel: "",
            diskUsage: 0.5,
            freeDiskGB: 100,
            triageFailure: "rules directory missing"
        )

        #expect(planner.statusPill == "triage failed")
        #expect(planner.headline.contains("didn't finish"))
        #expect(planner.steps.first?.id == "triage")
    }

    @Test("Triage reads as running, not clear, until its results are in")
    func triageIsNotClearBetweenScans() {
        let session = DashboardSessionState()
        #expect(session.beginTriageScan())
        // The first of triage's scans has ended; the others are still going.
        session.scanProgress.start()
        session.scanProgress.finish(itemsFound: 12)

        let planner = DashboardRoadmapPlanner(
            alerts: session.alerts,
            scanProgress: session.scanProgress,
            isTriageRunning: session.isTriageRequestInFlight,
            hasRunTriageScan: session.hasRunTriageScan,
            triageIsStale: session.triageIsStale,
            triageAgeLabel: session.triageAgeLabel,
            diskUsage: 0.5,
            freeDiskGB: 100
        )

        #expect(planner.statusPill == "triage running")
        #expect(planner.headline == "Building the cleanup roadmap")
        #expect(planner.steps.map(\.id) == ["triage-running"])
    }
}
