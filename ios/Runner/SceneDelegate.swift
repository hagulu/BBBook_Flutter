import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // 위젯을 눌러 앱이 처음 열린 경우, 플러그인 등록 시점과 관계없이 진입 주소를 남겨 둔다.
    for context in connectionOptions.urlContexts {
      HomeWidgetBridge.capture(context.url)
    }
    super.scene(scene, willConnectTo: session, options: connectionOptions)
  }
}
