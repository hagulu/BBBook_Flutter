import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../auth/providers/auth_access_providers.dart';
import '../../../book_note/providers/book_note_providers.dart';
import '../../../book_note/screens/widgets/book_note_list_sheet.dart';

/// 책 기록 상세의 "최신 노트에 메모 쓰기" 한 줄 띠. 읽는 중·잠시 멈춤에서 진행 바 바로
/// 아래에 놓여, 가장 최근에 손댄(노트 또는 메모) 노트를 눌러 곧바로 메모를 쓰러 간다.
/// 눈에 띄게 꾸미지 않고 아주 연한 면의 한 줄(`최신 노트에 메모 쓰기 · 12월 3일 노트`)로만
/// 두고, 아이콘은 포스트잇 모양의 메모지 하나만 쓴다. 진행 바(가는 선)와 그 아래 링크 줄
/// 사이에서 조용히 구분된다.
///
/// 노트가 있으면 가장 최근 노트의 이름을 옅게 이어 보이고, 눌러서 그 노트 상세를 열어
/// 최신 메모로 이동한 뒤 메모 작성 시트를 바로 띄운다(시트를 닫으면 노트 상세에
/// 머문다). 노트가 하나도 없으면 `새 노트에 메모 쓰기`로 보이고, 눌러서 새 노트
/// 화면을 열어 첫 메모 작성 시트를 바로 띄운다. 노트 목록을 아직 읽는 중이거나 읽지
/// 못했을 때는 노트가 있는지 알 수 없어 아무것도 그리지 않는다. 호출부가 읽는 중·잠시
/// 멈춤일 때만 이 띠를 둔다.
class WritingNoteTile extends ConsumerWidget {
  const WritingNoteTile({
    super.key,
    required this.userBookId,
    required this.bookTitle,
  });

  final int userBookId;
  final String bookTitle;

  /// 이 띠가 그려질 수 있는 조건: 소유자가 정해졌고 노트 목록 확인이 끝났다(빈 목록
  /// 포함). 간격을 정하는 [RecordEntryArea]와 같은 기준을 쓰도록 한 곳에 둔다.
  static bool isVisible({
    required int? ownerUserId,
    required List<Object?>? notes,
  }) => ownerUserId != null && notes != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownerUserId = ref.watch(recordOwnerIdProvider);
    final notes = ref.watch(bookNoteListProvider(userBookId)).valueOrNull;
    if (!isVisible(ownerUserId: ownerUserId, notes: notes)) {
      return const SizedBox.shrink();
    }

    // 목록은 최근 수정순이라 첫 항목이 가장 최근에 손댄 노트다. 노트가 없으면 새로
    // 만든다.
    final latest = notes!.isEmpty ? null : notes.first;
    final colors = AppColors.of(context);
    // 제목을 안 지은 노트는 시작한 날로 부른다("12월 3일 노트").
    final name = latest?.displayTitle;
    final title = latest == null ? '새 노트에 메모 쓰기' : '최신 노트에 메모 쓰기';

    void open() {
      FocusManager.instance.primaryFocus?.unfocus();
      openLatestNoteMemoComposer(
        context,
        ref,
        ownerUserId: ownerUserId!,
        userBookId: userBookId,
        bookTitle: bookTitle,
        latestNoteId: latest?.note.id,
      );
    }

    return Padding(
      // 진행 바와 간격을 둬서 두 덩어리가 구분되게 한다(그 아래 버튼과의 간격은
      // 묶어서 배치하는 쪽이 정한다).
      padding: const EdgeInsets.only(top: 16),
      child: Semantics(
        button: true,
        label: name == null ? title : '$title, $name',
        onTap: open,
        excludeSemantics: true,
        child: Material(
          color: colors.surfaceSubtle,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    // 이 영역에서 쓰는 유일한 아이콘: 포스트잇처럼 모서리가 접힌 메모지.
                    Icon(
                      PhosphorIconsRegular.noteBlank,
                      // 큰 글자에서 아이콘만 작아 보이지 않게 글자 배율을 따라간다(최대 26dp).
                      size: MediaQuery.textScalerOf(
                        context,
                      ).scale(18).clamp(18.0, 26.0),
                      color: colors.accentForeground,
                    ),
                    const SizedBox(width: 8),
                    // 한 문장처럼 읽히도록 동작과 노트 이름을 한 줄에 이어 둔다. 노트 이름은
                    // 어느 노트인지 알려 주는 보조라 옅게 둔다.
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: colors.textStrong,
                          ),
                          children: [
                            if (name != null)
                              TextSpan(
                                // 줄이 바뀔 때 가운뎃점이 줄 끝에 혼자 남지 않고 노트 이름과 함께 내려가게 한다.
                                text: '  ·\u00A0$name',
                                style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: colors.textMuted,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "최신 노트에 메모 쓰기" 동작. [latestNoteId] 노트(없으면 새 노트)를 열고 메모 작성
/// 시트를 바로 띄운다. 이 띠와 홈 화면 위젯의 메모 작성 진입이 함께 쓴다.
Future<void> openLatestNoteMemoComposer(
  BuildContext context,
  WidgetRef ref, {
  required int ownerUserId,
  required int userBookId,
  required String bookTitle,
  required int? latestNoteId,
  bool instant = false,
}) {
  return openBookNote(
    context,
    ref,
    ownerUserId: ownerUserId,
    userBookId: userBookId,
    bookTitle: bookTitle,
    noteId: latestNoteId,
    // 노트가 열리면 메모 작성 시트까지 바로 띄운다.
    openMemoComposerOnStart: true,
    instant: instant,
  );
}
