/// 위젯을 눌러 앱이 열릴 때 할 일. 기록 기능은 위젯에서 직접 처리하지 않고
/// 모두 앱의 기존 화면·기능으로 연결한다.
enum HomeWidgetLaunchAction {
  /// 책 기록 상세 화면 열기.
  detail('detail'),

  /// 책 기록 상세의 쪽수 입력칸에 바로 포커스(숫자 키보드).
  page('page'),

  /// 최신 노트(없으면 새 노트)의 메모 작성 시트를 바로 띄움.
  memo('memo'),

  /// 책 기록 상세의 완독 처리 흐름 실행.
  finish('finish'),

  /// 책장(내 서재) 탭으로 이동 — 빈 상태 안내에서 누른 경우.
  library('library'),

  /// 앱만 연다(로그아웃 상태 안내에서 누른 경우).
  app('app'),

  /// 홈 화면 위젯 설정 열기 — 위젯을 길게 눌러 "설정"을 고른 경우(Android 12+).
  settings('settings');

  const HomeWidgetLaunchAction(this.value);

  final String value;

  /// 책 한 권을 대상으로 하는 동작인지.
  bool get targetsBook =>
      this == detail || this == page || this == memo || this == finish;
}

/// 위젯 진입 주소(`bbbookwidget://open/?action=page&book=12&owner=3`)를 해석한 결과.
class HomeWidgetLaunch {
  const HomeWidgetLaunch({required this.action, this.userBookId, this.owner});

  final HomeWidgetLaunchAction action;
  final int? userBookId;

  /// 위젯이 그 책을 그릴 때의 기록 소유자(스냅샷 `owner`). 지금 계정과 다르면
  /// 다른 계정의 책 id이므로 열지 않는다.
  final String? owner;

  static const scheme = 'bbbookwidget';

  /// 규격에 맞지 않는 주소면 null. 책 대상 동작인데 책 id가 없으면 앱만 연다.
  static HomeWidgetLaunch? parse(String? raw) {
    if (raw == null) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != scheme) return null;
    final actionValue = uri.queryParameters['action'];
    final action = HomeWidgetLaunchAction.values
        .where((candidate) => candidate.value == actionValue)
        .firstOrNull;
    if (action == null) return null;
    final userBookId = int.tryParse(uri.queryParameters['book'] ?? '');
    if (action.targetsBook && userBookId == null) {
      return const HomeWidgetLaunch(action: HomeWidgetLaunchAction.app);
    }
    return HomeWidgetLaunch(
      action: action,
      userBookId: userBookId,
      owner: uri.queryParameters['owner'],
    );
  }
}
