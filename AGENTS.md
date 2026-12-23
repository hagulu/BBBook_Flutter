# 북꾸러미 앱

- `flutter analyze`까지만 확인한다. 앱 실행(`flutter run`, 에뮬레이터)은 하지 않고, 테스트는 요청 시에만 한다.
- 팝업, 로딩, 스낵바는 새로 만들지 않고 `lib/shared/widgets/`의 `AppAlert`, `AppConfirm`, `AppLoading`, `AppSnackBar`를 쓴다. `AppLoading.hide()`는 `finally`에서 호출한다.
- 아이콘은 `phosphor_icons`만 쓴다. `phosphor_flutter`는 최신 Flutter와 호환되지 않는다.
- 인증 API 호출 규칙: 요청은 `ApiClient`로만 보낸다. 401이면 토큰 재발급 후 1회 재시도하고, 실패하면 로그아웃한다.
- 색상은 `lib/core/theme/app_theme.dart`에 정의된 것만 쓴다.
- 로그는 `[작업명] key=value result=SUCCESS|FAIL reason=snake_case` 형식으로 쓴다. 민감 정보는 남기지 않고, 사용자 메시지에 내부 원인을 넣지 않는다.
