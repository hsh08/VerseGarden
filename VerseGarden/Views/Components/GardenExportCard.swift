import SwiftUI
import UIKit

/// Image-only content. Navigation, page controls and account-private models are
/// deliberately outside this view. Preview and export use this exact same view.
struct GardenExportCard: View {
    let content: GardenCardContent
    let template: GardenCardTemplate
    let theme: GardenCardTheme
    let stories: Bool
    let branding: GardenCardBranding
    private var ink: Color { theme.foreground }
    private var muted: Color { ink.opacity(0.66) }
    private let activities = [("필사", "pencil.line"), ("기도", "hands.sparkles.fill"), ("QT", "sun.max.fill")]
    private var activityCounts: [Int] { [content.writingCount, content.prayerCount, content.qtCount] }

    var body: some View {
        VStack(spacing: 14) {
            cardBody.frame(maxWidth: .infinity, maxHeight: .infinity)
            brandingFooter
        }
        .padding(.horizontal, 28)
        // 234px top / 246px bottom at 3x: keep story content clear of social UI.
        .padding(.top, stories ? 78 : 23)
        .padding(.bottom, stories ? 82 : 23)
        .frame(width: 360, height: stories ? 640 : 360)
        .foregroundStyle(ink)
        .background(theme.background)
        .clipped()
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .large)
    }

    @ViewBuilder var cardBody: some View {
        switch template {
        case .daily: daily
        case .streak: streak
        case .bloom:
            if content.isComplete { bloom } else { daily }
        case .statistics: statistics
        case .weekly: weekly
        case .monthly: monthly
        }
    }

    private var brandingFooter: some View {
        VStack(spacing: 10) {
            Rectangle().fill(ink.opacity(0.16)).frame(height: 0.7)
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "leaf.fill").font(.system(size: 10))
                    Text("VerseGarden").font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .fixedSize()
                Spacer(minLength: 0)
                if let handle = branding.displayedHandle {
                    Text(handle).font(.system(size: 11, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func eyebrow(_ title: String, date: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.system(size: 12, weight: .semibold))
            Spacer(minLength: 2)
            if let date { Text(date).font(.system(size: 10, weight: .medium)).foregroundStyle(muted) }
        }
    }

    private var daily: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("하루의 기록", date: content.dateLabel)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(content.completedCount)")
                    .font(.system(size: stories ? 116 : 88, weight: .bold, design: .rounded))
                Text("/ 3").font(.system(size: stories ? 38 : 30, weight: .light, design: .rounded)).foregroundStyle(muted)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text("오늘의 달성").font(.system(size: 12, weight: .semibold))
                    Text(content.isComplete ? "세 가지 모두 완료" : "하나씩, 차분히")
                        .font(.system(size: 10)).foregroundStyle(muted)
                }
            }
            Spacer(minLength: 0)
            if stories {
                VStack(spacing: 10) {
                    ForEach(0..<3) { index in activityRow(index) }
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(0..<3) { index in activityBadge(index) }
                }
            }
            Spacer(minLength: 0)
            Text(content.isComplete ? "말씀과 기도로 채운 하루" : "작은 기록이 정원이 되는 하루")
                .font(.system(size: stories ? 16 : 13, weight: .medium)).foregroundStyle(muted)
        }
    }

    private func activityBadge(_ index: Int) -> some View {
        let done = activityCounts[index] > 0
        return VStack(spacing: 7) {
            Image(systemName: activities[index].1)
                .font(.system(size: 20))
                .foregroundStyle(done ? theme.background : muted)
                .frame(width: 40, height: 40)
                .background(done ? ink : ink.opacity(0.08), in: Circle())
            Text(activities[index].0).font(.system(size: 12, weight: .semibold))
            Text(done ? "완료" : "대기").font(.system(size: 10)).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity)
    }

    private func activityRow(_ index: Int) -> some View {
        let done = activityCounts[index] > 0
        return HStack(spacing: 12) {
            Image(systemName: activities[index].1).font(.system(size: 22))
                .frame(width: 44, height: 44)
                .background(ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
            Text(activities[index].0).font(.system(size: 17, weight: .semibold))
            Spacer()
            Label(done ? "완료" : "대기", systemImage: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(done ? ink : muted)
        }
        .padding(10)
        .background(ink.opacity(done ? 0.045 : 0.02), in: RoundedRectangle(cornerRadius: 17))
    }

    private var streak: some View {
        VStack(spacing: stories ? 18 : 8) {
            eyebrow("연속 활동", date: content.dateLabel)
            Spacer(minLength: 0)
            Text("말씀과 함께 이어온")
                .font(.system(size: stories ? 18 : 14, weight: .medium)).foregroundStyle(muted)
            Text("\(content.activityStreak)")
                .font(.system(size: stories ? 164 : 110, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.3)
                .frame(maxWidth: .infinity)
            Text("일 연속 활동").font(.system(size: stories ? 28 : 21, weight: .semibold))
            Spacer(minLength: 0)
            Capsule().fill(AppColors.gardenSecondary).frame(width: 42, height: 3)
            Text("오늘의 기록을 내일의 습관으로.")
                .font(.system(size: stories ? 14 : 11)).foregroundStyle(muted)
        }
    }

    private var bloom: some View {
        VStack(spacing: stories ? 14 : 6) {
            eyebrow("피어난 하루", date: content.dateLabel)
            Spacer(minLength: 0)
            GardenBloomIllustration(stage: 9)
                .scaleEffect(stories ? 1.10 : 0.66)
                .frame(width: stories ? 230 : 156, height: stories ? 234 : 140)
                .background {
                    Circle().fill(AppColors.scripturePaper.opacity(theme == .green ? 1 : 0.6))
                        .frame(width: stories ? 238 : 154, height: stories ? 238 : 154)
                }
            Text("오늘도 꽃이 피었어요")
                .font(.system(size: stories ? 28 : 23, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.8)
            Text("말씀과 기도로 하루를 채웠어요.")
                .font(.system(size: stories ? 14 : 11)).foregroundStyle(muted)
            HStack(spacing: stories ? 20 : 14) {
                ForEach(0..<3) { index in
                    Label(activities[index].0, systemImage: activities[index].1)
                        .font(.system(size: stories ? 13 : 10, weight: .medium))
                }
            }
            Text("필사 · 기도 · QT 전체 달성")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(muted)
            Spacer(minLength: 0)
        }
    }

    private var statistics: some View {
        VStack(alignment: .leading, spacing: stories ? 17 : 12) {
            eyebrow("일일 통계", date: content.dateLabel)
            Text("하루를 채운 기록").font(.system(size: stories ? 29 : 24, weight: .bold))
            Spacer(minLength: 0)
            if stories {
                VStack(spacing: 9) {
                    ForEach(0..<3) { index in
                        HStack(spacing: 12) {
                            Image(systemName: activities[index].1).font(.system(size: 21)).frame(width: 30)
                            Text(activities[index].0).font(.system(size: 16, weight: .medium))
                            Spacer(minLength: 8)
                            number(activityCounts[index], unit: "회", size: 43)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 17))
                    }
                }
            } else {
                HStack(spacing: 9) {
                    ForEach(0..<3) { index in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(activities[index].0).font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
                            number(activityCounts[index], unit: "회", size: 32)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11).padding(.vertical, 13)
                        .background(ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            Rectangle().fill(ink.opacity(0.15)).frame(height: 0.7)
            HStack(alignment: .top, spacing: 16) {
                metric("연속 활동", value: content.activityStreak, size: stories ? 33 : 26)
                metric("연속 전체 달성", value: content.completeStreak, size: stories ? 33 : 26)
            }
            Spacer(minLength: 0)
        }
    }

    private var weekly: some View {
        VStack(alignment: .leading, spacing: stories ? 10 : 14) {
            periodHeader(content.week)
            Spacer(minLength: 0)
            if stories {
                VStack(spacing: 6) {
                    ForEach(content.week.days) { day in
                        HStack(spacing: 11) {
                            Text(day.weekday).font(.system(size: 14, weight: .semibold)).frame(width: 16)
                            Text("\(day.day)").font(.system(size: 12)).foregroundStyle(muted).frame(width: 24)
                            gardenCell(day, height: 24).frame(width: 36)
                            Spacer(minLength: 0)
                            Text(day.isFuture ? "예정" : (day.isComplete ? "전체 달성" : (day.activityCount > 0 ? "활동한 날" : "기록 없음")))
                                .font(.system(size: 11)).foregroundStyle(muted)
                            Text(day.isFuture ? "—" : "\(day.activityCount)회")
                                .font(.system(size: 12, weight: .semibold)).frame(width: 32, alignment: .trailing)
                        }
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(ink.opacity(day.isFuture ? 0.015 : 0.035), in: RoundedRectangle(cornerRadius: 11))
                    }
                }
            } else {
                HStack(spacing: 7) {
                    ForEach(content.week.days) { day in
                        VStack(spacing: 9) {
                            Text(day.weekday).font(.system(size: 11, weight: .medium))
                            gardenCell(day, height: 33)
                            Text("\(day.day)").font(.system(size: 10)).foregroundStyle(muted)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 20) {
                metric("활동한 날짜", value: content.week.activeDays, size: stories ? 32 : 29)
                metric("전체 달성 날짜", value: content.week.completeDays, size: stories ? 32 : 29)
            }
            if !stories { Text("월요일부터 일요일까지의 실제 기록").font(.system(size: 10)).foregroundStyle(muted) }
        }
    }

    private var monthly: some View {
        VStack(alignment: .leading, spacing: stories ? 16 : 8) {
            periodHeader(content.month)
            Spacer(minLength: 0)
            VStack(spacing: stories ? 6 : 3) {
                HStack(spacing: 4) {
                    ForEach(["월", "화", "수", "목", "금", "토", "일"], id: \.self) { day in
                        Text(day).font(.system(size: stories ? 11 : 9, weight: .medium)).foregroundStyle(muted)
                            .frame(maxWidth: .infinity)
                    }
                }.padding(.bottom, 4)
                ForEach(0..<monthRowCount, id: \.self) { row in
                    HStack(spacing: stories ? 6 : 4) {
                        ForEach(0..<7) { column in
                            let offset = row * 7 + column - content.month.leadingDays
                            if content.month.days.indices.contains(offset) {
                                gardenCell(content.month.days[offset], height: stories ? 32 : 20, showsDate: true)
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: stories ? 32 : 20)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if stories {
                HStack(spacing: 20) {
                    metric("활동한 날짜", value: content.month.activeDays, size: 32)
                    metric("전체 달성 날짜", value: content.month.completeDays, size: 32)
                }
            } else {
                Text("활동 \(content.month.activeDays)일   ·   전체 달성 \(content.month.completeDays)일")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(muted)
            }
        }
    }

    private var monthRowCount: Int { (content.month.leadingDays + content.month.days.count + 6) / 7 }

    private func periodHeader(_ period: GardenCardPeriod) -> some View {
        VStack(alignment: .leading, spacing: stories ? 7 : 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(period.title).font(.system(size: stories ? 29 : 24, weight: .bold))
                Spacer(minLength: 4)
                Text(period.state.rawValue).font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 4)
                    .background(ink.opacity(0.07), in: Capsule())
            }
            Text(period.rangeLabel).font(.system(size: stories ? 12 : 10)).foregroundStyle(muted)
        }
    }

    private func gardenCell(_ day: GardenCardDay, height: CGFloat, showsDate: Bool = false) -> some View {
        let dateInk: Color = day.isFuture && theme == .green ? .white.opacity(0.6)
            : (day.activityCount >= 3 ? .white : AppColors.gardenDeep.opacity(day.isFuture ? 0.45 : 1))
        return ZStack {
            RoundedRectangle(cornerRadius: stories ? 7 : 5)
                .fill(GrassCell.fillColor(for: min(day.activityCount, 4)).opacity(day.isFuture ? 0.28 : 1))
            if day.isComplete {
                Text("✿").font(.system(size: height * 0.58, weight: .bold)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 1)
            } else if showsDate {
                Text("\(day.day)").font(.system(size: stories ? 11 : 9, weight: .medium))
                    .foregroundStyle(dateInk)
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
    }

    private func number(_ count: Int, unit: String, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(count)").font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
            Text(unit).font(.system(size: 10)).foregroundStyle(muted)
        }
    }

    private func metric(_ label: String, value: Int, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 10, weight: .medium)).foregroundStyle(muted)
            number(value, unit: "일", size: size)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum GardenCardRenderer {
    @MainActor static func render(content: GardenCardContent, template: GardenCardTemplate,
        theme: GardenCardTheme, stories: Bool, branding: GardenCardBranding) -> UIImage? {
        guard content.templates.contains(template) else { return nil }
        let renderer = ImageRenderer(content: GardenExportCard(content: content, template: template,
            theme: theme, stories: stories, branding: branding))
        renderer.proposedSize = ProposedViewSize(width: 360, height: stories ? 640 : 360)
        renderer.scale = 3
        return renderer.uiImage
    }
}
