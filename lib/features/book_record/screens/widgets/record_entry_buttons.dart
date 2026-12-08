import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../book_community/screens/widgets/book_community_preview_section.dart';
import '../../../book_community/screens/widgets/book_sharing_sheet.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_note/screens/book_note_list_screen.dart';
import '../../../book_reflection/providers/book_reflection_providers.dart';
import '../../../book_reflection/screens/book_reflection_list_screen.dart';
import '../../providers/book_record_providers.dart';

/// 책 기록 상세의 진입 버튼: 노트 · 독후감 · 생각나눔. 작고 얇은 윤곽선 알약
/// 버튼에 이름만 둬서(아이콘·개수 없음) 화면을 무겁게 하지 않으면서 눌러 볼 수
/// 있다는 것이 보이게 한다. 왼쪽부터 내용 폭만큼만 차지하고, 좁은 폭·큰 글자에서는
/// 자연스럽게 다음 줄로 넘어간다. 내용은 이 화면에 펼치지 않고 눌러서 한 단계
/// 들어가서 본다.
///
/// - 노트·독후감은 각각 전체 목록 화면을 연다(비었으면 그 화면의 "쓰기" 버튼으로
///   첫 글을 쓴다).
/// - 생각나눔은 ISBN이 있는 책에서만 보이고, 누르면 시트에서 독자평·공개 독후감·
///   토론을 고른다.
/// - 읽고 싶음 책은 새로 쓰지 않으므로 이미 쓴 기록이 있는 종류만 보인다. 조회가
///   실패했으면 목록 화면에서 다시 시도할 수 있게 남긴다. 보일 버튼이 하나도
///   없으면 줄 자체를 접는다.
class RecordEntryButtons extends ConsumerWidget {
  const RecordEntryButtons({
    super.key,
    required this.userBookId,
    required this.bookTitle,
    required this.isbn13,
    this.topSpacing = 16,
  });

  final int userBookId;
  final String bookTitle;
  final String? isbn13;

  /// 위 요소와의 간격. 버튼의 터치 여유(약 9dp)가 시각 간격에 더해지므로 "메모 작성"
  /// 띠 바로 아래에서는 작게 준다.
  final double topSpacing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canWrite = ref.watch(canWriteRecordsProvider(userBookId));
    final notes = ref.watch(bookNoteListProvider(userBookId));
    final reflections = ref.watch(bookReflectionListProvider(userBookId));
    final isbn = isbn13;

    // 쓸 수 있는 책은 항상 보인다. 읽고 싶음은 기록이 있거나(또는 조회가 실패해
    // 확인할 수 없을 때만) 보인다. 재조회가 실패해도 Riverpod은 이전 값(빈
    // 목록일 수도 있다)을 쥐고 있어, 값이 없거나 비어 있을 때의 실패를 먼저 본다.
    bool visible(AsyncValue<List<Object?>> async) {
      final count = async.valueOrNull?.length;
      if (async.hasError && (count == null || count == 0)) return true;
      if (count == null) return canWrite;
      return canWrite || count > 0;
    }

    // 진행률 숫자 입력이 포커스를 쥔 채 화면을 떠나지 않도록 먼저 푼다.
    void go(void Function() open) {
      FocusManager.instance.primaryFocus?.unfocus();
      open();
    }

    final entries = <_Entry>[
      if (visible(notes))
        _Entry(
          label: '노트',
          semanticsLabel: '노트 보기',
          onTap: () => go(
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => BookNoteListScreen(
                  userBookId: userBookId,
                  bookTitle: bookTitle,
                ),
              ),
            ),
          ),
        ),
      if (visible(reflections))
        _Entry(
          label: '독후감',
          // 화면에는 "독후감"이지만, 다른 독자의 "공개 독후감"과 구분되게 내
          // 글임을 풀어서 읽는다.
          semanticsLabel: '내 독후감 보기',
          onTap: () => go(
            () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => BookReflectionListScreen(
                  userBookId: userBookId,
                  bookTitle: bookTitle,
                ),
              ),
            ),
          ),
        ),
      if (isbn != null && isbn.isNotEmpty)
        _Entry(
          label: '생각나눔',
          semanticsLabel: '생각나눔 열기',
          onTap: () => go(() async {
            final target = await pickBookCommunityTarget(context);
            if (target == null || !context.mounted) return;
            // 시트가 열려 있는 사이 동기화로 책이 바뀌었을 수 있으니, 닫힌 뒤 최신
            // 책의 ISBN으로 연다(그사이 삭제됐거나 ISBN이 없어졌으면 열지 않는다).
            final latest = ref
                .read(bookRecordControllerProvider(userBookId))
                .valueOrNull;
            final latestIsbn = latest?.isbn13;
            if (latest == null || latestIsbn == null || latestIsbn.isEmpty) {
              return;
            }
            await openBookCommunityTarget(
              context,
              isbn13: latestIsbn,
              bookTitle: latest.title,
              target: target,
            );
          }),
        ),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      // 버튼의 보이는 높이는 30dp로 얇게, 터치 영역은 버튼이 48dp까지 채운다.
      child: Wrap(
        spacing: 8,
        children: [for (final entry in entries) _EntryChip(entry: entry)],
      ),
    );
  }
}

class _Entry {
  const _Entry({
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
}

/// 윤곽선만 있는 얇은 알약 버튼(이름만). 평소에는 연한 브랜드색 윤곽선과 글자만
/// 보이고 누르는 동안만 연한 면이 채워진다 — 면·그림자·아이콘 없이 윤곽선의 모양으로
/// "눌러 볼 수 있는 것"임을 알린다. 보이는 높이는 30dp로 얇고, 터치 영역은 버튼이
/// 48dp까지 알아서 채운다. 윤곽선은 배경과 약 3:1 대비가 나오게 라이트·다크의
/// 투명도를 따로 둔다.
class _EntryChip extends StatelessWidget {
  const _EntryChip({required this.entry});

  final _Entry entry;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return OutlinedButton(
      onPressed: entry.onTap,
      style:
          OutlinedButton.styleFrom(
            foregroundColor: colors.textStrong,
            // 테마의 기본값은 전체 폭이라 최소 크기를 직접 정한다.
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            shape: const StadiumBorder(),
            side: BorderSide(
              color: colors.accentForeground.withValues(
                alpha: dark ? 0.42 : 0.70,
              ),
            ),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
          ).copyWith(
            // 누르는 동안만 연한 면으로 채운다.
            overlayColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed)
                  ? colors.accentSurface
                  : null,
            ),
          ),
      // 버튼의 기본 시맨틱(버튼·탭)은 그대로 두고 읽는 이름만 풀어서 덮는다.
      child: Semantics(
        label: entry.semanticsLabel,
        excludeSemantics: true,
        child: Text(entry.label),
      ),
    );
  }
}
