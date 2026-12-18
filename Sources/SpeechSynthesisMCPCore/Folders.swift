import Foundation

public enum Folders {
    public static func downloads(home: String = UserHome.path) -> String { home + "/Downloads" }

    public static func isInDownloads(_ path: String, home: String = UserHome.path) -> Bool {
        let folder = downloads(home: home)
        return path == folder || path.hasPrefix(folder + "/")
    }

    public static let scope =
        "write new audio files only in ~/Downloads and read no file"
}
