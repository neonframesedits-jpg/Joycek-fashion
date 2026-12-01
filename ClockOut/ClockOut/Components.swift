import SwiftUI

enum Theme {
    /// The one accent colour.
    static let accent = Color(red: 1.0, green: 0.62, blue: 0.22)
    static let background = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let card = Color.white.opacity(0.05)
    static let productive = accent
    static let neutral = Color.white.opacity(0.45)
    static let distracting = Color.white.opacity(0.22)

    static func color(for c: AppCategory) -> Color {
        switch c {
        case .productive: return productive
        case .neutral: return neutral
        case .distracting: return distracting
        case .uncategorized: return Color.white.opacity(0.12)
        }
    }
}

struct Card<Content: View>: View {
    var title: String
    var trailing: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if let trailing { Text(trailing).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            }
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct LabeledField<Content: View>: View {
    var label: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.callout)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ProgressRing: View {
    var progress: Double
    var size: CGFloat = 44
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.3), value: progress)
            Text("\(Int((progress * 100).rounded()))%")
                .font(.system(size: size * 0.24, weight: .semibold).monospacedDigit())
        }
        .frame(width: size, height: size)
    }
}

struct TaskRow: View {
    @EnvironmentObject var state: AppState
    var task: TaskItem
    var compact = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button {
                state.toggleDone(task)
            } label: {
                Image(systemName: icon)
                    .font(compact ? .body : .title3)
                    .foregroundStyle(task.status == .done ? Theme.accent : .secondary)
            }
            .buttonStyle(.plain)
            .help(task.status == .done ? "Mark not done" : "Mark done")

            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .strikethrough(task.status == .skipped)
                    .foregroundStyle(task.status == .pending ? .primary : .secondary)
                    .font(compact ? .body : .title3)
                if let time = task.time {
                    Text(time + (task.isOneOff ? " · one-off" : ""))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else if task.isOneOff {
                    Text("one-off").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Menu {
                Button("Done") { state.setStatus(.done, for: task.id) }
                Button("Skipped") { state.setStatus(.skipped, for: task.id) }
                Button("Not started") { state.setStatus(.pending, for: task.id) }
                if task.isOneOff {
                    Divider()
                    Button("Remove task", role: .destructive) { state.removeOneOff(task.id) }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, compact ? 2 : 4)
    }

    private var icon: String {
        switch task.status {
        case .done: return "checkmark.circle.fill"
        case .skipped: return "minus.circle"
        case .pending: return "circle"
        }
    }
}

struct FeedbackList: View {
    var lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(y: -2)
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
