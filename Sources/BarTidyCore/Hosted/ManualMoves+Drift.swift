/// macOS 27：放下图标时，MenuBarAgent 会给菜单栏里的图标重新编号，没有运行的应用不在其中，
/// 它们可能因此越过间隔器，下次启动时出现在错误的分区。
extension ManualMoves {
    /// - Parameters:
    ///   - previous: 拖动前保存的位置。
    ///   - current: 放下后保存的位置。
    ///   - present: 菜单栏里的图标的键，它们的新分区就是用户想要的。
    ///   - anchors: BarTidy 的间隔器的键。
    /// - Returns: 每个换了分区的图标应该回到哪里，按 MenuBarAgent 的键查。
    public static func drifted(
        previous: [String: Int],
        current: [String: Int],
        present: Set<String>,
        anchors: MenuBarAgentLayout.ZoneAnchors
    ) -> [String: MenuBarSection] {
        let spacers = [anchors.hiddenSpacerKey, anchors.alwaysHiddenSpacerKey]
        var moves: [String: MenuBarSection] = [:]
        for (key, position) in previous where !present.contains(key) && !spacers.contains(key) {
            guard let now = current[key],
                  let before = MenuBarAgentLayout.section(ofPosition: position, positions: previous, anchors: anchors),
                  before != MenuBarAgentLayout.section(ofPosition: now, positions: current, anchors: anchors) else {
                continue
            }
            moves[key] = before
        }
        return moves
    }
}
