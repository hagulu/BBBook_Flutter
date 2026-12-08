import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../discussion/utils/discussion_date.dart';
import '../../models/book_note.dart';

/// 노트 한 줄. 카드 없이 제목/메타 · 쪽수만 두고 행 사이를 가는 선으로 나눈다.
/// 눌러서 여는 행이라는 건 목록 형태 자체로 전달하고 화살표는 쓰지 않는다.
///
/// 순번([noteNumber])과 메모 개수·마지막 활동 시각·쪽수를 함께 보여준다. 제목을
/// 안 지은 노트는 [BookNoteSummary.displayTitle]("12월 3일 노트")로 부른다.
class BookNoteRow extends StatelessWidget {
  const BookNoteRow({
    super.key,
    required this.summary,
    required this.onTap,
    this.noteNumber,
  });

  final BookNoteSummary summary;
  final VoidCallback? onTap;

  /// 전체 목록에서 오래된 항목일수록 작은 번호가 붙는 순번.
  final int? noteNumber;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hasTitle = summary.hasTitle;
    final pageLabel = summary.pageLabel;
    final titleText = summary.displayTitle;

    // 화면 글을 대신해 읽히므로, 보이는 정보를 모두 담는다.
    final semanticsLabel = [
      noteNumber == null ? '노트' : '노트 $noteNumber',
      titleText,
      '메모 ${summary.memoCount}개',
      ?pageLabel,
    ].join(', ');

    return Semantics(
      button: onTap != null,
      label: semanticsLabel,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (noteNumber != null)
                  SizedBox(
                    width: 30,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        noteNumber.toString().padLeft(2, '0'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.controlInactive,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: hasTitle
                              ? FontWeight.w600
                              : FontWeight.w500,
                          letterSpacing: -0.2,
                          color: hasTitle
                              ? colors.textStrong
                              : colors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '메모 ${summary.memoCount}개 · '
                        '${formatRelativeDiscussionDate(summary.lastActivityAt)}',
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ],
                  ),
                ),
                if (pageLabel != null) ...[
                  const SizedBox(width: 12),
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      pageLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
