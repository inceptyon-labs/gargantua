import SwiftUI

/// Summary note shown after an editor extension uninstall, styled like `LoginItemsTrashNote`.
struct EditorReloadNote: View {
    let message: String

    var body: some View {
        Text(message)
            .font(GargantuaFonts.caption)
            .foregroundStyle(GargantuaColors.ink3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 480)
    }
}
