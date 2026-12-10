import 'dart:async';

import 'package:flutter/services.dart';

/// 홈 화면 위젯 네이티브 연결 창구(Android `HomeWidgetBridge.kt`,
/// iOS `HomeWidgetBridge.swift`).
///
/// - 앱 → 위젯: 스냅샷 JSON 저장과 위젯 다시 그리기, 표지 썸네일을 둘 공유 폴더 조회
/// - 위젯 → 앱: 위젯을 눌러 앱이 열린 경우의 진입 주소(`bbbookwidget://open/?...`)
///
/// 위젯 진입 주소는 네이티브가 보관해 두고 [takeLaunch]로 하나씩 꺼낸다. 앱이
/// 이미 떠 있을 때 새 진입이 오면 네이티브가 `launchAvailable`을 보내 꺼내 가게 한다.
class HomeWidgetPlatform {
  HomeWidgetPlatform._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'launchAvailable') _launchAvailable.add(null);
    });
  }

  static final instance = HomeWidgetPlatform._();

  static const _channel = MethodChannel('com.hagulu.nook.bbbook/home_widget');

  final _launchAvailable = StreamController<void>.broadcast();

  /// 앱이 떠 있는 동안 위젯 진입이 새로 들어왔다는 신호.
  Stream<void> get launchAvailable => _launchAvailable.stream;

  /// 위젯과 함께 쓰는 표지 썸네일 폴더 절대 경로. iOS에서 App Group이 설정되지
  /// 않았거나 플랫폼 채널이 없으면 null.
  Future<String?> sharedDirectory() =>
      _channel.invokeMethod<String>('getSharedDirectory');

  /// 스냅샷 JSON을 저장하고 놓여 있는 위젯을 모두 다시 그리게 한다.
  Future<void> saveSnapshot(String json) =>
      _channel.invokeMethod<void>('saveSnapshot', {'snapshot': json});

  /// 보관 중인 위젯 진입 주소 하나를 꺼낸다(없으면 null).
  Future<String?> takeLaunch() => _channel.invokeMethod<String>('takeLaunch');
}
