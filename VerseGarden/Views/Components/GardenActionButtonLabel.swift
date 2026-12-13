import SwiftUI

struct GardenActionButtonLabel: View {
    let title: String
    let icon: String
    let primary: Bool

    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .foregroundStyle(primary ? Color.white : AppColors.gardenDeep)
            .background(primary ? AppColors.gardenDeep : GardenTheme.softFill)
            .clipShape(RoundedRectangle(cornerRadius: AppRadius.button))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.button)
                    .stroke(AppColors.gardenDeep.opacity(primary ? 0 : 0.18), lineWidth: 1)
            }
    }
}
