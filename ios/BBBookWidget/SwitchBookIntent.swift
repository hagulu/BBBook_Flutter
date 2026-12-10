import AppIntents
import WidgetKit

/// 위젯의 좌우 화살표. 앱을 열지 않고 위젯 안에서 책을 바꾼다(iOS 17 인터랙티브 위젯).
struct SwitchBookIntent: AppIntent {
  static var title: LocalizedStringResource = "책 전환"
  static var isDiscoverable: Bool = false

  @Parameter(title: "위젯 종류")
  var kind: String

  @Parameter(title: "이동")
  var step: Int

  init() {}

  init(kind: WidgetKindKey, step: Int) {
    self.kind = kind.rawValue
    self.step = step
  }

  func perform() async throws -> some IntentResult {
    if let kind = WidgetKindKey(rawValue: kind) {
      WidgetStore.move(kind: kind, step: step)
    }
    return .result()
  }
}
