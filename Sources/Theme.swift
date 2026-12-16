import SwiftUI

extension Color {
    init(hex v: UInt32) {
        self.init(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
    }
}

/// Un jeu de couleurs complet. L'utilisateur en choisit un dans l'app.
struct Theme {
    let name: String
    let light: Bool
    let bg, hi, surf, on, line, ink, mut, gold, b1, b2, onb, lamp, off, red: Color

    init(_ name: String, light: Bool, _ v: [UInt32]) {
        self.name = name
        self.light = light
        let c = v.map { Color(hex: $0) }
        bg = c[0]; hi = c[1]; surf = c[2]; on = c[3]; line = c[4]; ink = c[5]; mut = c[6]
        gold = c[7]; b1 = c[8]; b2 = c[9]; onb = c[10]; lamp = c[11]; off = c[12]; red = c[13]
    }

    static let all: [Theme] = [
        Theme("سيف وان", light: false, [0x0D2C24, 0x18503F, 0x123A2F, 0x215546, 0x2D4E43, 0xF4EDDC, 0xA3B8AD, 0xEBB246, 0xF4ECD9, 0xE8DFCA, 0x0D2C24, 0xEBB246, 0x3D6153, 0xEE7A5C]),
        Theme("أسود وذهبي", light: false, [0x0B0B0C, 0x2A2620, 0x1F1D1A, 0x3A342A, 0x2E2B26, 0xF6EFE0, 0xAAA294, 0xE3C27A, 0xF7E3AD, 0xCFA752, 0x1B1609, 0xFFD98A, 0x4B463C, 0xD9774F]),
        Theme("زمردي", light: false, [0x04231D, 0x0C5142, 0x0B3B30, 0x15614F, 0x14493C, 0xF3F4E4, 0x9DC2B4, 0xE6CB86, 0xF8E7B5, 0xD6B262, 0x06281F, 0xFFE3A0, 0x2F6A5A, 0xEE7A5C]),
        Theme("ورق المصحف", light: true, [0xFBF4E2, 0xF0DFB8, 0xEFE2C4, 0xDCC79A, 0xE0D0A9, 0x2B2114, 0x76664A, 0x8C5F14, 0xA87828, 0x855A12, 0xFFF8E6, 0xF2C76A, 0xCDB98C, 0xB43C23]),
        Theme("أبيض وفيروزي", light: true, [0xFFFFFF, 0xCFECEC, 0xE4F3F3, 0xBFE0E0, 0xD5E6E7, 0x0C2B30, 0x55727A, 0x0A7280, 0x16909F, 0x086673, 0xFFFFFF, 0x7FD6D6, 0xA9CDD0, 0xE0643C]),
        Theme("عنابي", light: false, [0x260812, 0x6B1A33, 0x48101F, 0x7C2540, 0x54202F, 0xFBEEE6, 0xD0A3A8, 0xF0C39A, 0xFBDCBD, 0xD99C6C, 0x330A17, 0xFFC79A, 0x7C4350, 0xF29B78]),
        Theme("الفجر", light: true, [0xFDF3F0, 0xF6CFD0, 0xF8E0DE, 0xECBFC4, 0xEED3D1, 0x3A1C3A, 0x82627D, 0x8F3D6B, 0xB65A86, 0x8B3866, 0xFFF5F2, 0xFFB98F, 0xD5B3BF, 0xE0704F]),
    ]
    static func at(_ i: Int) -> Theme { all.indices.contains(i) ? all[i] : all[0] }
    static var saved: Theme { at(UserDefaults.standard.integer(forKey: "theme")) }

    var button: LinearGradient { LinearGradient(colors: [b1, b2], startPoint: .top, endPoint: .bottom) }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.all[0] }
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension Font {
    static func ui(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Alexandria-SemiBold" : "Alexandria-Regular", size: size)
    }
    static func ruqaa(_ size: CGFloat) -> Font { .custom("ArefRuqaa-Bold", size: size) }
    static func hafs(_ size: CGFloat) -> Font { .custom("KFGQPCUthmanicScriptHAFS", fixedSize: size) }
    static func surah(_ size: CGFloat) -> Font { .custom("surah-name-v4", fixedSize: size) }
}

func clock(_ t: Double) -> String {
    let s = Int(max(0, t))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}
