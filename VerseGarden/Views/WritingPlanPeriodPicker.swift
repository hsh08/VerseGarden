import SwiftUI

struct WritingPlanPeriodPicker: View {
    @Binding var startDate: Date
    @Binding var totalDays: Int
    let maximumDays: Int
    var isLocked = false
    private let calendar = Calendar.current

    private func endDate(after days: Int) -> Date {
        calendar.date(byAdding: .day, value: max(days - 1, 0), to: calendar.startOfDay(for: startDate)) ?? startDate
    }

    private func inclusiveDays(from start: Date, to end: Date) -> Int {
        let difference = calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end))
        return min(max(1, maximumDays), max(1, (difference.day ?? 0) + 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            GardenSectionHeader("필사 기간")
            DatePicker("시작일", selection: Binding(get: { startDate }, set: { value in
                let days = inclusiveDays(from: value, to: endDate(after: totalDays))
                startDate = calendar.startOfDay(for: value)
                totalDays = days
            }), displayedComponents: .date)
            DatePicker("종료일", selection: Binding(get: { endDate(after: totalDays) }, set: { value in
                totalDays = inclusiveDays(from: startDate, to: value)
            }), in: calendar.startOfDay(for: startDate)...endDate(after: max(maximumDays, totalDays)), displayedComponents: .date)
            if !isLocked {
                Menu("기간 빠른 선택") {
                    ForEach([7, 30, 100], id: \.self) { days in
                        Button("\(days)일") { totalDays = days }
                            .disabled(days > maximumDays)
                    }
                }
                Text("종료일을 눌러 직접 선택할 수 있어요. 하루에 한 절 이상 배정합니다.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("총 \(totalDays)일간의 필사 여정")
                .font(.subheadline.weight(.semibold)).foregroundStyle(GardenTheme.primary)
        }
        .datePickerStyle(.compact)
        .disabled(isLocked)
    }
}
