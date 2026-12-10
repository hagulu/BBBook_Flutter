import SwiftUI

/// 위젯 색. 앱 색 토큰(`lib/core/theme/app_theme.dart`의 AppPalette.light / AppPalette.dark)과 같은 값이다.
enum WidgetColors {
  static let background = dynamic(light: 0xFFFFFF, dark: 0x1A1A1A)  // surface
  static let textStrong = dynamic(light: 0x27311F, dark: 0xF0F0F0)
  static let textBody = dynamic(light: 0x454F3E, dark: 0xD4D4D4)
  static let textMuted = dynamic(light: 0x626E5B, dark: 0xB0B0B0)
  static let accent = dynamic(light: 0x556B3B, dark: 0xC4D98C)  // accentForeground
  static let progress = dynamic(light: 0x627D3E, dark: 0xB1CC76)  // progressFill
  static let track = dynamic(light: 0xDDE5D2, dark: 0x3A3A3A)  // border
  static let coverFill = dynamic(light: 0xCADB7A, dark: 0x40552D)  // accentFill(기본 표지)
  static let buttonFill = dynamic(light: 0xF1F5E9, dark: 0x242424)  // surfaceSubtle

  private static func dynamic(light: UInt32, dark: UInt32) -> Color {
    Color(
      UIColor { traits in
        let hex = traits.userInterfaceStyle == .dark ? dark : light
        return UIColor(
          red: CGFloat((hex >> 16) & 0xFF) / 255,
          green: CGFloat((hex >> 8) & 0xFF) / 255,
          blue: CGFloat(hex & 0xFF) / 255,
          alpha: 1
        )
      }
    )
  }
}

/// 앱과 같은 Phosphor Regular 아이콘(에셋 카탈로그의 벡터 템플릿 이미지).
enum WidgetIcon: String {
  case caretLeft = "caret_left"
  case caretRight = "caret_right"
  case bookOpen = "book_open"
  case noteBlank = "note_blank"
  case checkCircle = "check_circle"

  func image(size: CGFloat, color: Color) -> some View {
    Image(rawValue)
      .renderingMode(.template)
      .resizable()
      .scaledToFit()
      .frame(width: size, height: size)
      .foregroundStyle(color)
  }
}
