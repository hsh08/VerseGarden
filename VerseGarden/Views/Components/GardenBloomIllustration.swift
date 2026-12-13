import SwiftUI

// Each part responds independently to the timeline, so the petals open around the bud.
struct GardenBloomIllustration: View {
    let stage: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [Color.yellow.opacity(0.24), .clear], center: .center, startRadius: 2, endRadius: 85))
                .frame(width: 170, height: 170)
                .offset(y: -35)
                .opacity(stage >= 7 ? 1 : 0)

            GardenFlowerStem()
                .trim(from: 0, to: stage >= 2 ? 1 : 0)
                .stroke(AppColors.gardenDeep, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 160, height: 200)

            GardenFlowerLeaf()
                .fill(GardenTheme.primary)
                .frame(width: 42, height: 23)
                .scaleEffect(x: stage >= 3 ? 1 : 0.02, y: 1, anchor: .trailing)
                .rotationEffect(.degrees(-20))
                .offset(x: -20, y: 30)
                .opacity(stage >= 3 ? 1 : 0)
            GardenFlowerLeaf()
                .fill(AppColors.gardenDeep.opacity(0.85))
                .frame(width: 34, height: 20)
                .scaleEffect(x: stage >= 3 ? -1 : -0.02, y: 1, anchor: .center)
                .rotationEffect(.degrees(20))
                .offset(x: 17, y: 12)
                .opacity(stage >= 3 ? 1 : 0)

            ZStack {
                ForEach(0..<8) { index in
                    Ellipse()
                        .fill(LinearGradient(colors: [Color(red: 1, green: 0.92, blue: 0.66), AppColors.scripturePaper], startPoint: .bottom, endPoint: .top))
                        .overlay { Ellipse().stroke(Color.yellow.opacity(0.28), lineWidth: 0.7) }
                        .frame(width: 25, height: 58)
                        .scaleEffect(x: stage >= 6 ? 1 : 0.15, y: stage >= 6 ? 1 : 0.12, anchor: .bottom)
                        .offset(y: -28)
                        .rotationEffect(.degrees(Double(index) * 45))
                        .opacity(stage >= 5 ? 1 : 0)
                        .animation(reduceMotion ? nil : .spring(duration: 0.65, bounce: 0.08).delay(Double(index) * 0.018), value: stage >= 6)
                }
                Ellipse()
                    .fill(Color(red: 0.91, green: 0.74, blue: 0.30))
                    .frame(width: stage >= 6 ? 24 : 16, height: stage >= 6 ? 24 : 28)
                    .opacity(stage >= 4 ? 1 : 0)
            }
            .offset(y: -40)

            Ellipse()
                .fill(AppColors.gardenDeep)
                .frame(width: 10, height: 7)
                .offset(y: 90)
                .opacity(stage == 1 ? 1 : 0)
        }
        .frame(width: 190, height: 210)
        .accessibilityHidden(true)
    }
}

private struct GardenFlowerStem: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.height * 0.95))
        path.addQuadCurve(to: CGPoint(x: rect.midX, y: rect.height * 0.30), control: CGPoint(x: rect.midX + 9, y: rect.height * 0.63))
        return path
    }
}

private struct GardenFlowerLeaf: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
