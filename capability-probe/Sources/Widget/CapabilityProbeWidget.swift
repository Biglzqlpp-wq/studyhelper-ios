import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CapabilityProbeWidgetBundle: WidgetBundle {
    var body: some Widget {
        ProbeLiveActivityWidget()
    }
}

struct ProbeLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProbeActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "scope")
                    .font(.title3)
                    .foregroundStyle(Color(red: 0.85, green: 0.30, blue: 0.26))
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title)
                        .font(.headline)
                    Text("第 \(context.state.step) 步 · \(context.state.note)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.72))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "scope")
                        .foregroundStyle(Color(red: 0.85, green: 0.30, blue: 0.26))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("STEP \(context.state.step)")
                        .font(.caption.monospaced())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.note)
                        .font(.caption)
                }
            } compactLeading: {
                Image(systemName: "scope")
            } compactTrailing: {
                Text("\(context.state.step)")
                    .font(.caption2.monospaced())
            } minimal: {
                Image(systemName: "scope")
            }
            .keylineTint(Color(red: 0.85, green: 0.30, blue: 0.26))
        }
    }
}
