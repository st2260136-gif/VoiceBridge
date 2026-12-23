import Foundation

let left = 58, right = 61
enum Phase: String {
    case idle, deciding, opening, listening, finishing, restoring, syncing
}
struct Session {
    var phase: Phase = .idle
    var key = 0
    var since = 0.0
    var edited = 0.0
    var epoch = 0
    var revision = 0
    mutating func begin(_ code: Int, at now: Double) {
        epoch += 1
        key = code
        phase = .deciding
        since = now
        edited = now
        revision = 0
    }
    mutating func move(_ p: Phase, at now: Double) {
        phase = p
        since = now
    }
    func shouldOpen(at now: Double, released: Bool) -> Bool {
        guard phase == .deciding else { return false }
        if key == right { return released && now - since < 0.75 }
        return key == left && now - since >= 0.14
    }
    func stable(at now: Double, marked: Bool, hasText: Bool) -> Bool {
        phase == .finishing && hasText && !marked && revision > 0
            && now - max(edited,since) >= 0.72
    }
    mutating func consume(id: Int, sameWindow: Bool, sameClipboard: Bool,
                          clearModifiers: Bool, now: Double, delay: Double) -> Bool {
        guard phase == .syncing, epoch == id, sameWindow, sameClipboard, clearModifiers,
              now - since >= delay else { return false }
        move(.idle, at:now)
        return true
    }
}
func normalizedTitle(_ title: String) -> String? {
    let t = title.replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t.count <= 256,
          !t.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
          !["todesk","todesk远程控制","文件传输","设置","远程控制","file transfer","settings","*"].contains(t.lowercased())
    else { return nil }
    return t
}
func allowedTitle(_ title: String, expected: String?) -> Bool {
    guard let a = normalizedTitle(title), let e = expected, let b = normalizedTitle(e) else { return false }
    return a.caseInsensitiveCompare(b) == .orderedSame
}
func singleLine(_ text: String) -> String? {
    let s = text.components(separatedBy:.newlines).joined(separator:" ")
    guard !s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
          !s.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {return nil}
    return s
}

func optionSide(keyState: Bool, flags: UInt64, key: Int) -> Bool {
    let deviceMask: UInt64 = key == left ? 0x20 : 0x40
    return keyState || (flags & 0x80000 != 0 && flags & deviceMask != 0)
}

func canWriteResult(originalCount: Int, currentCount: Int, hasFreshText: Bool, verifiedFocus: Bool) -> Bool {
    verifiedFocus && hasFreshText && originalCount == currentCount
}
