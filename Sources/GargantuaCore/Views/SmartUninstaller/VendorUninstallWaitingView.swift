import SwiftUI

/// Shown while the app's own uninstaller is open.
struct VendorUninstallWaitingView: View {
    let viewModel: SmartUninstallerViewModel
    let appName: String
    let uninstaller: VendorUninstaller

    private var status: String {
        if !viewModel.isVendorUninstallerOpen { return "Opening \(uninstaller.name)." }
        if viewModel.vendorAppStillInstalled {
            return "\(appName) is still installed. If its uninstaller is still working, let it finish, then check again."
        }
        return "Finish in \(uninstaller.name). Gargantua will look for leftovers once \(appName) is gone."
    }

    var body: some View {
        VStack(spacing: GargantuaSpacing.space4) {
            AccretionDiskView(size: 48)

            Text("HOLDING ORBIT")
                .font(GargantuaFonts.sectionLabel)
                .tracking(3)
                .foregroundStyle(GargantuaColors.accretion)
                .accessibilityLabel("Waiting for \(uninstaller.name)")

            Text(status)
                .font(GargantuaFonts.body)
                .foregroundStyle(GargantuaColors.ink2)
                .multilineTextAlignment(.center)
                // Room for the longest message, so the buttons don't move when it changes.
                .frame(minHeight: 48, alignment: .top)

            HStack(spacing: GargantuaSpacing.space3) {
                button("Stop waiting", background: GargantuaColors.surface3, foreground: GargantuaColors.ink) {
                    viewModel.stopWaitingForVendorUninstaller()
                }
                button("Check again", background: GargantuaColors.accent, foreground: .white) {
                    viewModel.checkVendorUninstaller()
                }
            }
            .disabled(!viewModel.isVendorUninstallerOpen)

            Text("Stopping doesn't close the uninstaller.")
                .font(GargantuaFonts.caption)
                .foregroundStyle(GargantuaColors.ink3)
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func button(
        _ title: String, background: Color, foreground: Color, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(GargantuaFonts.label)
                .foregroundStyle(foreground)
                .padding(.vertical, GargantuaSpacing.space2)
                .padding(.horizontal, GargantuaSpacing.space4)
                .background(background)
                .clipShape(RoundedRectangle(cornerRadius: GargantuaRadius.small))
        }
        .buttonStyle(.plain)
    }
}
