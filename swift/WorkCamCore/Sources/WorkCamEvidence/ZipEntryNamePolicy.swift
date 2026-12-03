// FM-03 E19: the hostile-entry-name gate. Both ZIP writers (the
// in-memory ZipWriter and the streaming StreamingZipArchive) accept
// ARBITRARY entry names today - "../evil.txt" writes a path-traversal
// entry that extracts OUTSIDE the destination on naive extractors
// (the classic Zip Slip). This shared policy is the single source
// both writers enforce.
//
// The rule set (deliberately narrow - legitimate engineering names
// pass untouched):
//  - empty name refused
//  - absolute paths refused ("/etc/passwd", "\Windows\evil")
//  - drive letters refused ("C:evil", "c:\evil")
//  - any ".." path segment refused ("../x", "a/../../x", "..\x")
//  - control characters refused (< 0x20)
// Everything else - "photos/photo-1.jpg", "manifest.json", UTF-8,
// spaces, dots inside names ("photo.2026.jpg") - is legal.

public enum ZipEntryNamePolicy {

    /// Returns nil when the name is legal; otherwise the refusal
    /// reason (the callers wrap it in their typed errors).
    public static func refusalReason(_ name: String) -> String? {
        if name.isEmpty {
            return "empty entry name"
        }
        if name.contains(where: { $0.asciiValue.map { $0 < 0x20 }
                                         ?? false }) {
            return "control character in entry name"
        }
        let first = name[name.startIndex]
        if first == "/" || first == "\\" {
            return "absolute path in entry name"
        }
        // drive letters: any position, both cases (a "D:" deeper in
        // a path is still a Windows absolute reference)
        for segment in name.split(separator: "/", omittingEmptySubsequences: false) {
            for piece in segment.split(separator: "\\",
                                       omittingEmptySubsequences: false) {
                if piece.count >= 2, piece[piece.index(after: piece.startIndex)] == ":" {
                    return "drive-letter path in entry name"
                }
            }
        }
        for segment in name.split(separator: "/") {
            for piece in segment.split(separator: "\\") {
                if piece == ".." {
                    return "parent traversal in entry name"
                }
            }
        }
        return nil
    }
}
