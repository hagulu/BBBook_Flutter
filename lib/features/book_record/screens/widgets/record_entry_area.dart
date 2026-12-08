import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_note/providers/book_note_providers.dart';
import 'record_entry_links.dart';
import 'writing_note_tile.dart';

/// 진행 블록 아래 "최신 노트에 메모 쓰기" 띠와 노트·독후감·생각나눔 진입 링크 줄을 한 덩어리로 묶고
/// 둘 사이 간격을 한 곳에서 정한다. 링크 줄은 44dp 칸 가운데에 글자가 놓여 위아래로 이미 여백이
/// 있으므로, 띠가 그려질 때는 그 아래 4dp, 띠가 접히면(읽는 중·잠시 멈춤이 아니거나 노트 목록을
/// 아직 확인하지 못했을 때) 위 요소 아래 8dp만 둔다. 띠는 노트가 없어도("새 노트 만들기")
/// 그려지므로 노트 개수는 보지 않는다.
class RecordEntryArea extends ConsumerWidget {
  const RecordEntryArea({
    super.key,
    required this.userBookId,
    required this.bookTitle,
    required this.isbn13,
    required this.showWritingNote,
  });

  final int userBookId;
  final String bookTitle;
  final String? isbn13;

  /// 읽는 중·잠시 멈춤일 때만 "최신 노트에 메모 쓰기" 띠를 둔다.
  final bool showWritingNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    final notes = ref.watch(bookNoteListProvider(userBookId)).valueOrNull;
    // 띠가 그려지는 조건은 띠 위젯과 같은 기준을 쓴다 — 어긋나면 접힌 띠 옆에 간격만
    // 남는다.
    final hasWritingNote =
        showWritingNote &&
        WritingNoteTile.isVisible(ownerUserId: ownerUserId, notes: notes);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasWritingNote)
          WritingNoteTile(userBookId: userBookId, bookTitle: bookTitle),
        RecordEntryLinks(
          userBookId: userBookId,
          bookTitle: bookTitle,
          isbn13: isbn13,
          topSpacing: hasWritingNote ? 4 : 8,
        ),
      ],
    );
  }
}
