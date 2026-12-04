import SwiftUI

/// Completed tasks, newest first, opened from the panel's right-click menu. The only
/// place archived tasks show up; any of them can be put back on the panel.
struct ArchiveView: View {
    let store: Store
    let onClose: () -> Void

    /// Past this many rows the list scrolls instead of growing the window.
    private static let maxRows = 10

    var body: some View {
        SheetContainer(width: 340) {
            VStack(alignment: .leading, spacing: 0) {
                SheetHeader(title: "완료한 작업", onClose: onClose)
                Group {
                    if store.archive.isEmpty {
                        Text("완료한 작업 없음")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                    } else if store.archive.count > Self.maxRows {
                        ScrollView { rows }
                            .frame(height: CGFloat(Self.maxRows) * 40)
                    } else {
                        rows
                    }
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
        }
        .onExitCommand(perform: onClose)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(store.archive) { item in
                ArchiveRow(item: item) {
                    withAnimation(.snappy(duration: 0.22)) { store.restore(item.id) }
                }
            }
        }
    }
}

private struct ArchiveRow: View {
    let item: WorkItem
    let restore: () -> Void
    @State private var over = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 12, weight: .medium))
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 6)
            if over {
                Button("되돌리기", action: restore)
                    .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .trailing)))
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 40)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(over ? Theme.rowHover : .clear)
        )
        .contentShape(Rectangle())
        .onHover { over = $0 }
        .animation(Theme.hoverAnimation, value: over)
        .contextMenu {
            Button("패널로 되돌리기", action: restore)
        }
    }

    /// "12월 1일 완료 · 마감 12월 5일"
    private var detail: String {
        var parts: [String] = []
        if let completedAt = item.completedAt { parts.append("\(Self.day.string(from: completedAt)) 완료") }
        parts.append("마감 \(Self.day.string(from: item.due))")
        return parts.joined(separator: " · ")
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.setLocalizedDateFormatFromTemplate("MMMd")
        return f
    }()
}
