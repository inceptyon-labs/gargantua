import Foundation

extension ClaudeCodeAgentSessionController {
    /// The status line for a run that exited non-zero: the exit status, plus Claude Code's own
    /// error (from the `result` line, else the last stderr line), plus a sign-in hint when that
    /// error is about authentication.
    func failureMessage(exitCode: Int32) -> String {
        let base = ClaudeCodeAgentError.processFailed(exitCode).localizedDescription
        guard let detail = Self.failureDetail(terminalResult: terminalResult, events: events) else { return base }
        var message = "\(base) \(detail)"
        if Self.isSignInProblem(detail) {
            message += " Run claude in Terminal and sign in with /login, then try again."
        }
        return message
    }

    nonisolated static func failureDetail(
        terminalResult: ClaudeCodeStreamTerminalResult?,
        events: [ClaudeCodeAgentTranscriptEvent]
    ) -> String? {
        var candidates: [String] = []
        if let terminalResult, terminalResult.isError {
            candidates += terminalResult.errors
            candidates += [terminalResult.resultText].compactMap { $0 }
        }
        let stderrLines = events.filter { $0.stream == .stderr }
            .flatMap { $0.message.split(whereSeparator: \.isNewline).map(String.init) }
        candidates += stderrLines.reversed()
        let detail = candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return detail.map { $0.count > 300 ? String($0.prefix(300)) + "…" : $0 }
    }

    nonisolated static func isSignInProblem(_ text: String) -> Bool {
        let lowered = text.lowercased()
        return ["oauth", "/login", "log in", "authenticat", "api key", "unauthorized", "401"]
            .contains { lowered.contains($0) }
    }
}
