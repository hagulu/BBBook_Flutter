import 'dart:convert';

/// 홈 화면 위젯이 그릴 내용 전체. 앱이 만들어 공유 저장소에 JSON으로 두면
/// Android·iOS 위젯이 그대로 읽어 그린다(위젯은 앱 DB를 직접 읽지 않는다).
///
/// 책 전환·선택 유지는 위젯 쪽(네이티브)이 [books] 순서를 기준으로 처리한다.
/// 그래서 [books]는 "가장 최근에 독서 기록을 남긴 책"이 맨 앞인 순서로 둔다 —
/// 위젯이 처음 놓이면 맨 앞 책을 보여주고, 화살표로 이 순서대로 돈다.
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot._({
    required this.state,
    required this.owner,
    required this.books,
  });

  /// 로그아웃했거나 아직 앱을 쓸 수 없는 상태. 이전 사용자의 책을 남기지 않는다.
  const HomeWidgetSnapshot.signedOut()
    : this._(state: HomeWidgetState.signedOut, owner: '', books: const []);

  /// [owner]의 읽는 중 책 목록. 비어 있으면 빈 상태 안내를 그린다.
  factory HomeWidgetSnapshot.books({
    required String owner,
    required List<HomeWidgetBook> books,
  }) => HomeWidgetSnapshot._(
    state: books.isEmpty ? HomeWidgetState.empty : HomeWidgetState.ready,
    owner: owner,
    books: books,
  );

  /// 위젯 쪽 JSON 규격 버전. 필드 의미가 바뀌면 올린다.
  static const schemaVersion = 1;

  final HomeWidgetState state;

  /// 기록 소유자 구분 값. 위젯은 이 값이 바뀌면(로그아웃·계정 변경) 위젯마다
  /// 기억해 둔 책 선택을 버리고 처음부터 보여준다.
  final String owner;
  final List<HomeWidgetBook> books;

  /// [opacity]는 위젯 바탕 불투명도(%), [theme]은 위젯 테마(system·light·dark) —
  /// 둘 다 앱 설정이라 책 내용과 따로 정해져 발행 때 싣는다.
  Map<String, Object?> toJson({int opacity = 100, String theme = 'system'}) => {
    'version': schemaVersion,
    'opacity': opacity,
    'theme': theme,
    'state': state.value,
    'owner': owner,
    // 책마다 소유자를 함께 싣는다 — 위젯이 진입 주소를 만들 때 책 id와 소유자를
    // 같은 스냅샷에서 읽게 한다(계정 전환 중 섞이지 않게).
    'books': [
      for (final book in books) {...book.toJson(), 'owner': owner},
    ],
  };

  String encode({int opacity = 100, String theme = 'system'}) =>
      jsonEncode(toJson(opacity: opacity, theme: theme));
}

enum HomeWidgetState {
  ready('ready'),
  empty('empty'),
  signedOut('signedOut');

  const HomeWidgetState(this.value);

  final String value;
}

/// 위젯에 보이는 책 한 권. 글자는 앱이 미리 만들어 두고 위젯은 그대로 그린다
/// (쪽수 문구 규칙을 두 플랫폼에 다시 구현하지 않기 위함).
class HomeWidgetBook {
  const HomeWidgetBook({
    required this.userBookId,
    required this.title,
    required this.author,
    required this.pageLabel,
    required this.percent,
    required this.canRecordPage,
    required this.coverFileName,
  });

  final int userBookId;
  final String title;
  final String? author;

  /// 진행 문구. 전체 쪽수를 알면 `120 / 300쪽`, 모르면 `120쪽`, 오디오북은
  /// `오디오북`. 아직 읽은 쪽이 없고 전체 쪽수도 모르면 null(문구 없음).
  final String? pageLabel;

  /// 0~100. 전체 쪽수를 모르면 null이고, 위젯은 진행률·진행률 바를 숨긴다.
  final int? percent;

  /// 앱의 쪽수 입력칸이 있는 책인지(전체 쪽수 또는 오디오북 진행률 상한을 앎).
  /// false면 위젯이 "쪽수" 버튼을 숨긴다.
  final bool canRecordPage;

  /// 공유 폴더 안 표지 썸네일 파일 이름. 없으면 위젯이 기본 표지를 그린다.
  final String? coverFileName;

  Map<String, Object?> toJson() => {
    'id': userBookId,
    'title': title,
    'author': author,
    'pageLabel': pageLabel,
    'percent': percent,
    'pageInput': canRecordPage,
    'cover': coverFileName,
  };
}
