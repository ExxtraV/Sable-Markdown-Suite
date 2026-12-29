import SwiftUI
import AppKit

/// The Outline folder's headings laid out along a dramatic arc, so a story's shape is visible at a glance.
/// Untagged headings are spread evenly along a classic rise-and-fall curve; tagged ones (Climax, Midpoint…)
/// sit at their usual place on it. Clicking a point opens the outline at that heading.
struct StoryTimelinePage: View {
    let project: URL
    let open: (URL, NSRange) -> Void
    @State private var points: [StoryBeatPoint] = []
    @State private var loading = true
    @AppStorage("writingTheme") private var themeName = "graphite"

    private let columnWidth: CGFloat = 128
    /// The arc takes the height World gives it, within reason.
    @State private var chartHeight: CGFloat = 260

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Story Timeline").font(.title3.weight(.semibold)).accessibilitySectionHeading()
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if points.isEmpty {
                emptyState
            } else {
                GeometryReader { proxy in
                    ScrollView(.horizontal) {
                        chart.padding(.top, 10).padding(.bottom, 4).frame(minHeight: proxy.size.height, alignment: .center)
                    }
                    .onChange(of: proxy.size.height, initial: true) { _, height in chartHeight = min(460, max(220, height - 40)) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Story arc")
                .accessibilityValue(arcSummary)
                legend
            }
        }
        .padding(.horizontal, 28).padding(.top, 60).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await load() }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 32)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text("Nothing in the Outline folder yet.").foregroundStyle(.secondary)
            Text("Add headings there — chapters, acts, or beats — and they'll show up here. Tag one in parentheses, like “(Climax)”, to pin it to its place on the arc.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            Spacer()
        }.frame(maxWidth: .infinity)
    }

    private var chart: some View {
        let width = max(560, CGFloat(points.count) * columnWidth)
        return ZStack(alignment: .bottomLeading) {
            Path { path in
                for (index, point) in points.enumerated() {
                    let position = self.position(index, point, width: width)
                    if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
                }
            }
            .stroke(Color.accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .accessibilityHidden(true)

            ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                let position = self.position(index, point, width: width)
                VStack(spacing: 6) {
                    Text(point.title).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        .frame(width: columnWidth - 14).multilineTextAlignment(.center)
                    if let beat = point.beat { Text(beat.rawValue).font(.system(size: 9, weight: .semibold)).foregroundStyle(.primary) }
                }
                .fixedSize()
                // The arc runs behind the words, not through them.
                .padding(.horizontal, 4).padding(.vertical, 2)
                // Soft edges, so nothing shows where the page has haze or shading.
                .background { Color(nsColor: WritingTheme.named(themeName).background).opacity(0.85).blur(radius: 5) }
                .position(x: position.x, y: max(20, position.y - 34))
                // The point's own button speaks the title and beat, so the written label isn't read a second time.
                .accessibilityHidden(true)

                Button { open(point.url, point.range) } label: {
                    Circle().fill(point.beat != nil ? color(for: point.beat!) : Color.accentColor)
                        .frame(width: point.beat != nil ? 11 : 7, height: point.beat != nil ? 11 : 7)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1))
                        // A bigger target than the dot, for the pointer and for a keyboard focus ring.
                        .frame(width: 22, height: 22).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .position(position)
                .help(point.beat != nil ? "\(point.title) — \(point.beat!.rawValue)" : point.title)
                .accessibilityLabel(StoryTimelineSummary.label(for: point))
                .accessibilityValue(StoryTimelineSummary.value(for: point, at: index, of: points.count))
                .accessibilityHint("Opens the outline at this heading")
            }
        }
        .frame(width: width, height: chartHeight, alignment: .bottomLeading)
    }

    private func position(_ index: Int, _ point: StoryBeatPoint, width: CGFloat) -> CGPoint {
        let x = points.count > 1 ? CGFloat(index) / CGFloat(points.count - 1) * (width - columnWidth) + columnWidth / 2 : width / 2
        let y = chartHeight - 16 - CGFloat(point.height) * (chartHeight - 60)
        return CGPoint(x: x, y: y)
    }

    /// What the arc says, for VoiceOver before it reaches any one point.
    private var arcSummary: String { StoryTimelineSummary.arc(points) }

    private func color(for beat: StoryBeat) -> Color {
        switch beat {
        case .inciting: return .yellow
        case .rising: return .orange
        case .midpoint: return .teal
        case .climax: return .red
        case .falling: return .purple
        case .resolution: return .green
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Wraps in a narrow window. The color is in the dot alone, so the words read on any theme.
            FlowLayout(spacing: 14) {
                ForEach(StoryBeat.allCases, id: \.self) { beat in
                    HStack(spacing: 5) {
                        Circle().fill(color(for: beat)).overlay(Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1)).frame(width: 8, height: 8)
                        Text(beat.rawValue).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityHidden(true)
            Text("Click a point, or Tab to one and press Space, to open it in the outline.").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        let target = project
        let found = await Task.detached(priority: .userInitiated) { StoryTimeline.points(project: target) }.value
        points = found
        loading = false
    }
}
