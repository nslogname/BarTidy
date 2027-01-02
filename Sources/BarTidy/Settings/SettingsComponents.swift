import SwiftUI

/// 布局页里的一组选项，样子与其他页面的分组表单一致。
struct SettingsCard<Content: View>: View {
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.shape.fill(.quinary))
            .overlay(Self.shape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
}

/// 左边是标题和说明，右边是开关。
struct SettingsToggleRow: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let hint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// 页面顶部的提醒，右边可以放按钮。
struct NoticeBar<Content: View, Actions: View>: View {
    private static var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    let symbolName: String
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) { content }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Self.shape.fill(Color.orange.opacity(0.1)))
        .overlay(Self.shape.strokeBorder(Color.orange.opacity(0.22), lineWidth: 1))
    }
}
