import CryptoKit
import ImageIO
import SwiftUI
import UIKit

// Copied only into a disposable app with its own bundle ID and App Group.
// This runner never authenticates or inserts any activity records.
struct GardenShareRenderQAView: View {
    @State private var result = "Rendering share cards…"
    var body: some View {
        Text(result).padding().task {
            let report: [String: Any]
            do {
                let count = try GardenShareRenderQA.run()
                result = "PASS: \(count) in-memory image renders"
                report = ["status": "PASS", "renders": count,
                    "checks": ["six templates / both aspect ratios", "1080x1080 and 1080x1920", "nonblank output", "content fits above branding footer", "visible/hidden/missing public handle", "long Korean nickname", "1/7/30/100/10000 streak", "six-row month", "Bloom rejects incomplete day", "PNG metadata excludes private identifiers"]]
            } catch {
                result = "FAIL: \(error)"
                report = ["status": "FAIL", "error": String(describing: error)]
            }
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("garden-share-render-results.json")
            try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: url)
            print(result)
        }
    }
}

enum GardenShareRenderQA {
    enum Failure: Error { case check(String) }
    @MainActor static func run() throws -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 12))!
        let activities = [GardenActivityType.scriptureCopy, .prayer, .qtCompleted].map {
            GardenActivity(type: $0, title: "PRIVATE_TITLE", contentPreview: "PRIVATE_BODY", createdAt: now)
        }
        let full = GardenCardContent(achievement: GardenAchievement(activities: activities, calendar: calendar, now: now), date: now, month: now)
        let visible = GardenCardBranding(publicHandle: "@gardenQA", showsPublicHandle: true)
        var count = 0
        func require(_ condition: Bool, _ note: String) throws {
            guard condition else { throw Failure.check(note) }
        }
        @MainActor func render(_ content: GardenCardContent, _ template: GardenCardTemplate, _ theme: GardenCardTheme,
                              _ stories: Bool, _ branding: GardenCardBranding) throws -> Data {
            try autoreleasepool {
                let card = GardenExportCard(content: content, template: template, theme: theme, stories: stories, branding: branding)
                let measuring = UIHostingController(rootView: card.cardBody
                    .environment(\.dynamicTypeSize, .large)
                    .frame(width: 304).fixedSize(horizontal: false, vertical: true))
                let ideal = measuring.sizeThatFits(in: CGSize(width: 304, height: CGFloat.greatestFiniteMagnitude))
                let available: CGFloat = stories ? 441 : 275
                try require(ideal.height <= available + 1, "content overflow: \(template) / story=\(stories), \(ideal.height) > \(available)")
                guard let image = GardenCardRenderer.render(content: content, template: template, theme: theme, stories: stories, branding: branding),
                      let cg = image.cgImage, let png = image.pngData() else { throw Failure.check("nil image") }
                try require(cg.width == 1080 && cg.height == (stories ? 1920 : 1080), "pixel resolution")
                var pixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
                let made = pixels.withUnsafeMutableBytes { storage -> Bool in
                    guard let context = CGContext(data: storage.baseAddress, width: 64, height: 64, bitsPerComponent: 8,
                        bytesPerRow: 64 * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                    context.draw(cg, in: CGRect(x: 0, y: 0, width: 64, height: 64))
                    return true
                }
                try require(made, "pixel sample")
                let levels = Set(stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) + Int(pixels[$0+1]) + Int(pixels[$0+2]) })
                try require(levels.count > 12, "blank image: \(template) / \(stories)")
                if let source = CGImageSourceCreateWithData(png as CFData, nil),
                   let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) {
                    let description = String(describing: metadata)
                    for token in ["PRIVATE_TITLE", "PRIVATE_BODY", "PRIVATE_UID", "private@example.invalid"] {
                        try require(!description.contains(token), "private metadata")
                    }
                }
                count += 1
                return Data(SHA256.hash(data: png))
            }
        }
        for (index, template) in GardenCardTemplate.allCases.enumerated() {
            for story in [false, true] {
                _ = try render(full, template, GardenCardTheme.allCases[(index + (story ? 1 : 0)) % 3], story, visible)
            }
        }
        let shown = try render(full, .daily, .cream, false, visible)
        let hidden = try render(full, .daily, .cream, false, GardenCardBranding(publicHandle: "@gardenQA", showsPublicHandle: false))
        let absent = try render(full, .daily, .cream, false, GardenCardBranding(publicHandle: nil, showsPublicHandle: true))
        try require(shown != hidden && hidden == absent, "handle visibility must affect only its rendering")
        let long = GardenCardBranding(publicHandle: "@" + String(repeating: "말씀과함께자라는정원", count: 8), showsPublicHandle: true)
        for story in [false, true] { _ = try render(full, .daily, .green, story, long) }
        for streak in [7, 30, 100, 10000] {
            var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(full)) as! [String: Any]
            object["activityStreak"] = streak
            let fixture = try JSONDecoder().decode(GardenCardContent.self, from: JSONSerialization.data(withJSONObject: object))
            for story in [false, true] { _ = try render(fixture, .streak, .white, story, visible) }
        }
        let march = calendar.date(from: DateComponents(year: 2026, month: 3, day: 1))!
        let sixRows = GardenCardContent(achievement: GardenAchievement(activities: [], calendar: calendar, now: now), date: march, month: march)
        for story in [false, true] { _ = try render(sixRows, .monthly, .cream, story, visible) }
        let incomplete = GardenCardContent(achievement: GardenAchievement(activities: [], calendar: calendar, now: now), date: now, month: now)
        try require(GardenCardRenderer.render(content: incomplete, template: .bloom, theme: .cream, stories: false, branding: visible) == nil, "incomplete Bloom exported")
        return count
    }
}
