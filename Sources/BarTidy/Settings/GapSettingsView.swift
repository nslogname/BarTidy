import SwiftUI
import BarTidyCore

/// Adds, styles and removes gaps. Changes show in the menu bar right away; only moving a gap goes through the draft.
struct GapSettingsView: View {
    @ObservedObject var appState: AppState

    private var language: AppLanguage { appState.preferences.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                        appState.gapEditor?.addGap()
                    }
                } label: {
                    Label(appState.t(.gapAdd), systemImage: "plus")
                }
                .disabled(appState.isReconciling)
                Text(appState.t(.gapsHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach($appState.preferences.gaps) { $gap in
                row(for: $gap)
            }
        }
    }

    private func row(for gap: Binding<MenuBarGap>) -> some View {
        HStack(spacing: 10) {
            Text(sectionTitle(of: gap.wrappedValue))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)

            Slider(
                value: Binding(get: { gap.wrappedValue.width }, set: { gap.wrappedValue.width = $0.rounded() }),
                in: MenuBarGap.widthRange
            )
                .frame(width: 130)
                .accessibilityLabel(appState.t(.gapWidth))
            Text("\(Int(gap.wrappedValue.width)) pt")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)

            Picker(appState.t(.gapMark), selection: gap.mark) {
                ForEach(MenuBarGap.Mark.allCases) { mark in
                    Text(mark.localizedTitle(lang: language)).tag(mark)
                }
            }
            .fixedSize()

            if gap.wrappedValue.mark == .symbol {
                Picker("", selection: gap.symbolName) {
                    ForEach(MenuBarGap.symbolNames, id: \.self) { name in
                        Image(systemName: name).tag(name)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }

            if gap.wrappedValue.mark != .none {
                Picker(appState.t(.gapColor), selection: gap.color) {
                    ForEach(MenuBarGap.MarkColor.allCases) { color in
                        Text(color.localizedTitle(lang: language)).tag(color)
                    }
                }
                .fixedSize()
            }

            Spacer()

            Button(role: .destructive) {
                appState.gapEditor?.removeGap(gap.wrappedValue)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(appState.t(.gapRemove))
            .disabled(appState.isReconciling)
        }
        .font(.caption)
        .controlSize(.small)
    }

    private func sectionTitle(of gap: MenuBarGap) -> String {
        let section = MenuBarSection.allCases.first { appState.draftOrder[$0]?.contains(gap.persistenceKey) == true }
        return (section ?? .shown).localizedTitle(lang: language)
    }
}

/// A gap in a Layout Manager strip. The outline keeps empty gaps visible.
struct GapTile: View {
    let gap: MenuBarGap
    let language: AppLanguage
    let isDragging: Bool
    let alwaysHiddenEnabled: Bool
    let onMoveTo: (MenuBarSection) -> Void
    let onRemove: () -> Void

    /// Narrow gaps would be hard to grab.
    private static let minimumWidth: CGFloat = 14

    private static let height: CGFloat = 26

    var body: some View {
        Image(nsImage: GapImage.image(for: gap))
            .foregroundStyle(.white)
            .frame(width: max(Self.minimumWidth, gap.width), height: Self.height)
            .contentShape(Rectangle())
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            )
            .opacity(isDragging ? 0.35 : 1)
            .help(L10n.text(.gapName, lang: language))
            .contextMenu {
                Button(L10n.text(.menuMoveToShown, lang: language)) { onMoveTo(.shown) }
                Button(L10n.text(.menuMoveToHidden, lang: language)) { onMoveTo(.hidden) }
                if alwaysHiddenEnabled {
                    Button(L10n.text(.menuMoveToAlwaysHidden, lang: language)) { onMoveTo(.alwaysHidden) }
                }
                Divider()
                Button(L10n.text(.gapRemove, lang: language), role: .destructive) { onRemove() }
            }
    }
}
