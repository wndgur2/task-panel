import SwiftUI

/// The settings window's archive tab: completed tasks, newest first. The only place
/// archived tasks show up; any of them can be put back on the panel.
struct ArchivePane: View {
    let store: Store
    /// The settings pane's height, so the empty state sits in its middle.
    var minHeight: CGFloat = 220
    @State private var confirmClear = false

    var body: some View {
        if store.archive.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "archivebox")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(L("완료한 작업이 없어요"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(L("패널에서 작업을 완료하면 여기에 모여요."))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, minHeight: minHeight)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L("{count}개 · 포인터를 올리면 되돌리거나 지울 수 있어요.", ["count": store.archive.count]))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button(L("전체 삭제…")) { confirmClear = true }
                        .buttonStyle(PillButtonStyle(kind: .quiet, size: .small))
                }
                .padding(.horizontal, 4)
                // A long list scrolls with the settings window itself.
                rows
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.fieldFill))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            }
            .alert(L("완료한 작업 {count}개를 모두 삭제할까요?", ["count": store.archive.count]), isPresented: $confirmClear) {
                Button(L("모두 삭제"), role: .destructive) {
                    withAnimation(.snappy(duration: 0.22)) { store.clearArchive() }
                }
                Button(L("취소"), role: .cancel) {}
            } message: {
                Text(L("삭제한 작업은 되돌릴 수 없어요."))
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(store.archive) { item in
                ArchiveRow(item: item, restore: {
                    withAnimation(.snappy(duration: 0.22)) { store.restore(item.id) }
                }, delete: {
                    withAnimation(.snappy(duration: 0.22)) { store.deleteArchived(item.id) }
                })
            }
        }
        .padding(4)
    }
}

private struct ArchiveRow: View {
    let item: WorkItem
    let restore: () -> Void
    let delete: () -> Void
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
                HStack(spacing: 4) {
                    Button(L("되돌리기"), action: restore)
                        .buttonStyle(PillButtonStyle(kind: .secondary, size: .small))
                    IconButton(symbol: "trash", help: L("삭제"), action: delete)
                }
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
            Button(L("패널로 되돌리기"), action: restore)
            Divider()
            Button(L("삭제"), role: .destructive, action: delete)
        }
    }

    /// "12월 1일 완료 · 마감 12월 5일"
    private var detail: String {
        var parts: [String] = []
        if let completedAt = item.completedAt { parts.append(L("{date} 완료", ["date": Self.day.string(from: completedAt)])) }
        parts.append(L("마감 {date}", ["date": Self.day.string(from: item.due)]))
        return parts.joined(separator: " · ")
    }

    private static var day: DateFormatter { Fmt.localDate("MMMd") }
}
