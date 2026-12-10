/// 책 기록 상세를 열면서 바로 이어서 실행할 기존 기능.
enum BookRecordLaunchAction {
  /// 진행률의 쪽수 입력칸에 포커스(숫자 키보드).
  pageInput,

  /// "최신 노트에 메모 쓰기"와 같은 동작(최신 노트의 메모 작성 시트).
  memo,

  /// 독서 상태를 완독으로 바꾸는 기존 완독 처리 흐름.
  finish,
}

/// 책 기록 상세에 넘기는 일회성 실행 요청(홈 화면 위젯 진입 등).
///
/// 화면을 여는 쪽이 한 번 만들어 넘기고, 화면은 책을 처음 그릴 때 [consume]으로
/// 한 번만 꺼내 쓴다 — 경로가 다시 그려져도 같은 동작이 반복되지 않는다.
class BookRecordLaunchRequest {
  BookRecordLaunchRequest(this.action);

  final BookRecordLaunchAction action;
  bool _consumed = false;

  /// 아직 실행하지 않았으면 true를 돌려주고 실행한 것으로 표시한다.
  bool consume() {
    if (_consumed) return false;
    _consumed = true;
    return true;
  }
}
