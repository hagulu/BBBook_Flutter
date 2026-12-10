import Flutter
import UIKit
import WidgetKit

/// 앱(Flutter)과 홈 화면 위젯(BBBookWidget 확장)을 잇는 채널
/// (`lib/features/home_widget/data/home_widget_platform.dart`).
///
/// - `saveSnapshot`: 앱이 만든 위젯 내용을 App Group 저장소에 두고 위젯을 다시 그리게 한다.
/// - `getSharedDirectory`: 위젯 확장도 읽을 수 있는 표지 썸네일 폴더(App Group 컨테이너).
/// - `takeLaunch`: 위젯을 눌러 앱이 열린 진입 주소(`bbbookwidget://open/?...`)를 꺼낸다.
///
/// 위젯 진입 주소는 이 플러그인이 scene 이벤트에서 먼저 처리했다고 알려, Flutter 기본
/// 딥링크(주소 → 라우트)로 넘어가지 않게 한다.
final class HomeWidgetBridge: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  static let appGroupId = "group.com.hagulu.nook.bbbook"
  static let snapshotKey = "home_widget.snapshot"
  static let urlScheme = "bbbookwidget"
  private static let coverDirectoryName = "home_widget"

  /// 가장 최근 위젯 진입 주소. 플러그인 등록 전에 scene이 먼저 받는 경우를 위해 정적으로 둔다.
  private static var pendingLaunch: String?

  private var channel: FlutterMethodChannel?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = HomeWidgetBridge()
    let channel = FlutterMethodChannel(
      name: "com.hagulu.nook.bbbook/home_widget",
      binaryMessenger: registrar.messenger()
    )
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addSceneDelegate(instance)
  }

  /// [url]이 위젯 진입 주소면 보관하고 true. `SceneDelegate`와 이 플러그인이 함께 쓴다.
  @discardableResult
  static func capture(_ url: URL?) -> Bool {
    guard let url, url.scheme == urlScheme else { return false }
    pendingLaunch = url.absoluteString
    return true
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getSharedDirectory":
      result(Self.sharedDirectory()?.path)
    case "saveSnapshot":
      guard
        let arguments = call.arguments as? [String: Any],
        let json = arguments["snapshot"] as? String
      else {
        result(FlutterError(code: "INVALID_SNAPSHOT", message: "snapshot is required", details: nil))
        return
      }
      guard let defaults = UserDefaults(suiteName: Self.appGroupId) else {
        result(FlutterError(code: "APP_GROUP_UNAVAILABLE", message: "App Group is not configured", details: nil))
        return
      }
      defaults.set(json, forKey: Self.snapshotKey)
      WidgetCenter.shared.reloadAllTimelines()
      result(nil)
    case "takeLaunch":
      let launch = Self.pendingLaunch
      Self.pendingLaunch = nil
      result(launch)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func sharedDirectory() -> URL? {
    guard
      let container = FileManager.default.containerURL(
        forSecurityApplicationGroupIdentifier: appGroupId
      )
    else { return nil }
    let directory = container.appendingPathComponent(coverDirectoryName, isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func consume(_ contexts: Set<UIOpenURLContext>) -> Bool {
    var handled = false
    for context in contexts where Self.capture(context.url) {
      handled = true
    }
    if handled {
      channel?.invokeMethod("launchAvailable", arguments: nil)
    }
    return handled
  }

  // MARK: - FlutterSceneLifeCycleDelegate

  func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    guard let contexts = connectionOptions?.urlContexts else { return false }
    return consume(contexts)
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    consume(URLContexts)
  }
}
