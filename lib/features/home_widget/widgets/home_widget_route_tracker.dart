import 'package:flutter/widgets.dart';

/// 루트 내비게이터에 쌓인 화면을 아래부터 순서대로 기억한다.
///
/// 홈 화면 위젯으로 진입할 때 위에 쌓인 화면을 걷어 내기 전에, 그 사이에 작성 중인
/// 시트·다이얼로그나 닫기를 막는 화면이 있는지 미리 확인하는 데 쓴다
/// ([NavigatorState]는 쌓인 화면 목록을 공개하지 않는다).
class HomeWidgetRouteTracker extends NavigatorObserver {
  final List<Route<dynamic>> _routes = [];

  /// 아래(루트)부터 위 순서의 화면 목록.
  List<Route<dynamic>> get routes => List.unmodifiable(_routes);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) {
      if (index >= 0) _routes.removeAt(index);
    } else if (index >= 0) {
      _routes[index] = newRoute;
    } else {
      _routes.add(newRoute);
    }
  }
}

/// 루트 내비게이터(GoRouter)에 등록되는 단일 인스턴스.
final homeWidgetRouteTracker = HomeWidgetRouteTracker();
