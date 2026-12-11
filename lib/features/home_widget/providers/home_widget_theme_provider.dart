import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 홈 화면 위젯 테마. 앱 화면 테마와 따로 고른다(기기 설정).
enum HomeWidgetTheme {
  /// 기기 다크 모드를 따른다.
  system('system'),
  light('light'),
  dark('dark');

  const HomeWidgetTheme(this.value);

  /// 스냅샷 JSON `theme` 값(Android `WidgetSnapshot.THEME_*`, iOS `WidgetSnapshot.theme`).
  final String value;
}

/// 홈 화면 위젯 테마 설정. 바뀌면 위젯 발행기가 다시 발행한다.
final homeWidgetThemeProvider =
    NotifierProvider<HomeWidgetThemeController, HomeWidgetTheme>(
      HomeWidgetThemeController.new,
    );

class HomeWidgetThemeController extends Notifier<HomeWidgetTheme> {
  static const _key = 'home_widget_theme';

  /// 저장값을 읽기 전에 사용자가 이미 고른 경우 읽은 값으로 덮어쓰지 않는다.
  bool _selected = false;
  Future<void> _pendingSave = Future<void>.value();

  @override
  HomeWidgetTheme build() {
    unawaited(_load());
    return HomeWidgetTheme.system;
  }

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(_key);
      final theme = HomeWidgetTheme.values
          .where((candidate) => candidate.value == saved)
          .firstOrNull;
      if (theme != null && !_selected) state = theme;
    } catch (_) {
      developer.log('[위젯 테마 조회] result=FAIL reason=preferences_read_failed');
    }
  }

  /// [theme]을 적용하고 저장한다. 빠르게 연달아 골라도 마지막 값이 마지막으로 저장된다.
  Future<void> select(HomeWidgetTheme theme) {
    _selected = true;
    state = theme;
    final save = _pendingSave.then((_) async {
      try {
        final preferences = await SharedPreferences.getInstance();
        if (!await preferences.setString(_key, theme.value)) {
          developer.log(
            '[위젯 테마 저장] result=FAIL reason=preferences_write_failed',
          );
        }
      } catch (_) {
        developer.log('[위젯 테마 저장] result=FAIL reason=preferences_write_failed');
      }
    });
    _pendingSave = save;
    return save;
  }
}
