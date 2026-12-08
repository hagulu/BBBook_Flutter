import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_note/providers/book_note_providers.dart';
import 'record_entry_buttons.dart';
import 'writing_note_tile.dart';

/// 진행 블록 아래 "메모 작성" 띠와 노트·독후감·생각나눔 버튼을 한 덩어리로 묶고
/// 둘 사이 간격을 한 곳에서 정한다. 첫 요소 앞은 16dp이고, 띠가 실제로 그려질 때
/// 그 아래 버튼은 8dp(버튼의 터치 여유가 더해져 시각 간격은 약 17dp)다. 띠가
/// 접히면(노트가 없거나 읽는 중이 아닐 때) 버튼이 첫 요소로 16dp를 받는다.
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

  /// 읽는 중·잠시 멈춤일 때만 "메모 작성" 띠를 둔다.
  final bool showWritingNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    final notes = ref.watch(bookNoteListProvider(userBookId)).valueOrNull;
    final hasWritingNote =
        showWritingNote &&
        ownerUserId != null &&
        notes != null &&
        notes.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasWritingNote)
          WritingNoteTile(userBookId: userBookId, bookTitle: bookTitle),
        RecordEntryButtons(
          userBookId: userBookId,
          bookTitle: bookTitle,
          isbn13: isbn13,
          topSpacing: hasWritingNote ? 8 : 16,
        ),
      ],
    );
  }
}
