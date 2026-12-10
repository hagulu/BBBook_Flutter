import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 홈 화면 위젯 바탕 불투명도(%). 기기 설정이라 계정과 무관하게 유지한다.
/// 바뀌면 위젯 발행기가 새 값으로 다시 발행한다.
final homeWidgetOpacityProvider =
    NotifierProvider<HomeWidgetOpacityController, int>(
      HomeWidgetOpacityController.new,
    );

class HomeWidgetOpacityController extends Notifier<int> {
  static const _key = 'home_widget_background_opacity';

  /// 기본값: 완전히 불투명.
  static const defaultValue = 100;

  /// 설정 화면에서 고를 수 있는 간격(%).
  static const step = 10;

  /// 저장값을 읽기 전에 사용자가 이미 고른 경우 읽은 값으로 덮어쓰지 않는다.
  bool _selected = false;
  Future<void> _pendingSave = Future<void>.value();

  @override
  int build() {
    unawaited(_load());
    return defaultValue;
  }

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getInt(_key);
      if (saved != null && !_selected) state = _normalize(saved);
    } catch (_) {
      developer.log('[위젯 불투명도 조회] result=FAIL reason=preferences_read_failed');
    }
  }

  /// [percent]를 적용하고 저장한다. 빠르게 연달아 골라도 마지막 값이 마지막으로 저장된다.
  Future<void> select(int percent) {
    _selected = true;
    final value = _normalize(percent);
    state = value;
    final save = _pendingSave.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        if (!await preferences.setInt(_key, value)) {
          developer.log(
            '[위젯 불투명도 저장] result=FAIL reason=preferences_write_failed',
          );
        }
      } catch (_) {
        developer.log(
          '[위젯 불투명도 저장] result=FAIL reason=preferences_write_failed',
        );
      }
    });
    _pendingSave = save;
    return save;
  }

  static int _normalize(int percent) =>
      ((percent.clamp(0, 100) / step).round() * step).toInt();
}
