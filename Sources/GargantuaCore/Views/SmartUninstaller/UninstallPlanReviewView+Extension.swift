import SwiftUI

/// What an extension uninstall will do beyond trashing files.
struct EditorExtensionPlanPreview: Sendable, Equatable {
    var stoppedProcessNames: [String] = []
    var commands: [String] = []

    /// Computed off the main actor: walks the process table and stats the editor CLI.
    static func compute(for plan: UninstallPlan) -> EditorExtensionPlanPreview {
        guard let reference = plan.app.editorExtension else { return EditorExtensionPlanPreview() }
        let samples = DefaultPathProcessTerminator().processes(under: plan.actionableItems.map(\.path))
        let names = Set(samples.map { sample in
            sample.executablePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? sample.command
        })
        let commands = EditorExtensionCLIUninstaller().invocations(for: reference).map(\.displayCommand)
        return EditorExtensionPlanPreview(stoppedProcessNames: names.sorted(), commands: commands)
    }
}

struct EditorExtensionBanner: View {
    let preview: EditorExtensionPlanPreview
    let showsCommands: Bool

    private var lines: [String] {
        var result: [String] = []
        if !preview.stoppedProcessNames.isEmpty {
            result.append("Gargantua will stop: \(preview.stoppedProcessNames.joined(separator: ", "))")
        }
        if showsCommands {
            result += preview.commands.map { "Runs: \($0)" }
        }
        return result
    }

    var body: some View {
        if !lines.isEmpty {
            HStack(alignment: .top, spacing: GargantuaSpacing.space2) {
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(GargantuaColors.review)

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(GargantuaFonts.caption)
                            .foregroundStyle(GargantuaColors.review)
                            .textSelection(.enabled)
                    }
                }

                Spacer()
            }
            .padding(.vertical, GargantuaSpacing.space2)
            .padding(.horizontal, GargantuaSpacing.space5)
            .background(GargantuaColors.review.opacity(0.08))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(lines.joined(separator: ". ")))
        }
    }
}
