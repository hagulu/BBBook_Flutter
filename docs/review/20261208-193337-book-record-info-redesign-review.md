# 리뷰 결과

## 요약

- `design/book-record-info-redesign`의 로컬 `develop` 분기점 `3cfc4e5`부터 `0ab60a7`까지 커밋 5개와 변경 파일 90개를 검토했다. 검토 시작 시 작업 트리는 깨끗했다. 검색 결과 가림 1건과 화면·데이터 처리 문제 6건을 확인했다. `flutter analyze`와 `git diff --check`는 통과했고, 앱 실행과 테스트는 생략했다.

## 문제점

1. **[P2] 키보드를 연 채 완독 검색의 마지막 결과를 온전히 볼 수 없다.** 셸의 `resizeToAvoidBottomInset: false` 때문에 키보드가 올라와도 책장 본문의 뷰포트는 그대로다. 검색 결과 끝 여백도 하단 내비게이션 높이만 반영하므로 키보드가 그보다 높으면 마지막 행이 최대 스크롤 위치에서도 가려진다. [메인 셸](../../lib/app/main_shell.dart#L197), [완독 검색과 목록](../../lib/features/bookshelf/screens/widgets/finished_tab_view.dart#L533), [목록 하단 여백](../../lib/features/bookshelf/screens/widgets/finished_tab_view.dart#L690)
2. **[P3] 책장 상단 검색 아이콘에는 실행할 동작이 없다.** `BookshelfScreen`이 `onSearchPressed`를 전달하지 않으므로 새 `IconButton`은 항상 비활성 상태다. 아이콘에는 활성 색을 직접 지정해 기존 완독 탭의 검색을 찾는 사용자에게 동작하는 버튼처럼 보인다. [책장 화면](../../lib/features/bookshelf/screens/bookshelf_screen.dart#L201), [검색 버튼](../../lib/features/bookshelf/screens/widgets/bookshelf_tab_bar.dart#L158), [기존 완독 검색 진입점](../../lib/features/bookshelf/screens/widgets/finished_tab_view.dart#L540)
3. **[P3] `최신 노트에 메모 쓰기`가 더 오래된 노트를 선택할 수 있다.** 노트와 메모의 수정 시각을 SQLite `TEXT`의 `MAX`로 비교한다. Dart의 ISO 문자열은 마이크로초가 0이면 뒷자리 3개를 생략한다. 같은 밀리초의 `03:10:11.123Z`와 `03:10:11.123456Z`를 SQLite에서 내림차순 정렬하면 더 이른 `.123Z`가 먼저 온다. 같은 비교가 메모 집계에도 쓰이고, 바로 가기는 결과의 첫 노트를 열기 때문에 잘못된 노트에 메모를 이어 쓸 수 있다. [노트 정렬 쿼리](../../lib/features/book_note/data/book_note_dao.dart#L62), [동기화 시 수정 시각 저장](../../lib/features/book_note/data/book_note_dao.dart#L973), [최신 노트 선택](../../lib/features/book_record/screens/widgets/writing_note_tile.dart#L47)
4. **[P3] 완독했던 책을 다시 읽을 때 `N일째`가 나오지 않는다.** 읽는 중 상태에서도 이전 `finishedAt`이 남아 있으면 `_isFinishedLike`가 참이다. 그 결과 `elapsedDays`를 계산해서 넘겨도 `ReadingPeriod`가 이를 버리고 과거 완독일을 표시한다. 완독 후 읽는 중으로 변경하고 시작일을 지정하면 확인할 수 있다. [독서 기간 호출부](../../lib/features/book_record/screens/book_record_screen.dart#L433), [완독일 표시 조건](../../lib/features/book_record/screens/book_record_screen.dart#L557), [기간 위젯 분기](../../lib/features/book_record/screens/widgets/reading_period.dart#L61), [상태 변경 시 기존 완독일 보존](../../lib/features/bookshelf/models/book_item.dart#L304)
5. **[P3] 완독까지 걸린 날짜 수가 일광 절약 시간 전환을 가로지르면 하루 짧게 표시될 수 있다.** `daysBetween`은 로컬 자정 사이의 경과 시간을 24시간 단위로 자른다. 시계가 한 시간 앞당겨지는 날의 자정부터 다음 날 자정까지는 23시간이므로, 두 달력 날짜를 포함해 2일이어야 하는 기간이 1일로 표시된다. [완독 기간 계산](../../lib/features/book_record/screens/widgets/reading_period.dart#L51)
6. **[P3] 가로 화면에서 `지금 열린 토론이 없어요` 안내가 배정된 영역을 넘친다.** 빈 상태에 화면 높이의 45%를 고정으로 준다. 화면 높이 390dp에서는 176dp가 채 안 되지만, 기본 글자 크기에서도 공통 상태 위젯의 여백·제목·설명·48dp 버튼을 합치면 200dp를 넘는다. 큰 글자에서는 `전체 토론 보기` 버튼이 더 쉽게 잘린다. [토론 빈 상태 높이](../../lib/features/discussion/screens/discussion_list_screen.dart#L188), [공통 상태 위젯의 여백](../../lib/shared/widgets/app_state_view.dart#L103), [버튼 최소 높이](../../lib/shared/widgets/app_state_view.dart#L221)
7. **[P3] 독후감 저장과 동기화가 관계없는 책의 커뮤니티 조회까지 유발한다.** 검색 상세는 책 ID가 있는 경우 계정 전체의 `bookReflectionSyncVersionProvider`가 오를 때마다 현재 ISBN의 미리보기를 다시 요청한다. 이 값은 로컬 저장 직후와 서버 반영 직후 모두 오르므로 두 시점에 각각 조회할 수 있다. 비공개 독후감 편집이나 다른 책의 독후감 일괄 반영에서도 같은 요청이 발생한다. [커뮤니티 미리보기 구독](../../lib/features/book_community/screens/widgets/book_community_preview_section.dart#L76), [편집기 저장](../../lib/features/book_reflection/screens/book_reflection_editor_screen.dart#L473), [서버 반영 알림](../../lib/features/book_reflection/providers/book_reflection_providers.dart#L26)

## 개선 제안

1. 키보드가 열리면 책장 본문에 `viewInsets.bottom`을 반영해 결과를 스크롤할 수 있게 한다. 떠 있는 하단 메뉴의 위치는 셸에서 별도로 처리한다.
2. 상단 검색 아이콘은 연결할 동작이 준비된 뒤 노출한다.
3. 저장된 시각을 같은 정밀도의 정렬 키로 정규화한 뒤 메모 집계와 노트 정렬에 같은 값을 사용한다. 기존 데이터의 밀리초·마이크로초 혼용도 처리한다.
4. 읽는 중인 책의 `N일째` 표시 조건을 과거 완독일 표시 조건과 분리한다. 사용자가 과거 완독일에 접근하는 경로도 함께 유지한다.
5. `daysSince`와 같은 방식으로 날짜 부분을 UTC에 옮겨 달력 날짜 차이를 센다.
6. 토론 빈 상태에 최소 높이를 주고 콘텐츠가 더 높으면 목록과 함께 스크롤되도록 한다.
7. 실제 공개 개수에 영향을 주는 서버 변경을 책 단위로 알리고, 해당 ISBN의 미리보기만 무효화한다.
