import AppKit

enum FolderAccess {
    /// 让用户选中一个受保护的文件夹。在打开面板里选中就等于授权，重新启动后仍然有效。
    /// - Returns: 选对了文件夹时返回 true。
    @MainActor
    static func request(_ folder: URL, message: String, prompt: String) -> Bool {
        let folder = folder.standardizedFileURL
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = message
        panel.prompt = prompt
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK && panel.url?.standardizedFileURL.path == folder.path
    }
}
