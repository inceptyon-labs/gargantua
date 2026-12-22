import SwiftUI

/// Plan-review strip that offers the app's own uninstaller, or says how the last run of it went.
struct VendorUninstallBanner: View {
    let appName: String
    let uninstaller: VendorUninstaller?
    let notice: VendorUninstallNotice?
    let hasLeftovers: Bool
    let onRun: () -> Void

    private var message: String {
        switch notice {
        case .removed where hasLeftovers:
            "\(appName) was removed by its own uninstaller. These files were left behind."
        case .removed:
            "\(appName) was removed by its own uninstaller. Nothing was left behind."
        case .stillInstalled:
            "\(appName) is still installed. Its uninstaller was canceled or didn't finish."
        case nil:
            "\(appName) includes its own uninstaller. Run it first and Gargantua will look for leftovers afterward."
        }
    }

    var body: some View {
        if uninstaller != nil || notice != nil {
            HStack(spacing: GargantuaSpacing.space2) {
                Image(systemName: notice == .removed ? "checkmark.circle.fill" : "shippingbox.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)

                Text(message)
                    .font(GargantuaFonts.caption)
                    .foregroundStyle(GargantuaColors.ink)

                Spacer()

                if uninstaller != nil {
                    Button(action: onRun) {
                        Text(notice == .stillInstalled ? "Run it again" : "Run it first")
                            .font(GargantuaFonts.label)
                            .foregroundStyle(GargantuaColors.ink)
                            .padding(.vertical, GargantuaSpacing.space1)
                            .padding(.horizontal, GargantuaSpacing.space3)
                            .background(GargantuaColors.surface3)
                            .clipShape(RoundedRectangle(cornerRadius: GargantuaRadius.small))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, GargantuaSpacing.space2)
            .padding(.horizontal, GargantuaSpacing.space5)
            .background(tint.opacity(0.08))
        }
    }

    private var tint: Color {
        switch notice {
        case .removed: GargantuaColors.safe
        case .stillInstalled: GargantuaColors.review
        case nil: GargantuaColors.accretion
        }
    }
}
