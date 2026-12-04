import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../bookshelf/models/book_status.dart';
import '../../models/record_labels.dart';

/// 책 기록에서 가장 먼저 봐야 하는 독서 상태. 알약·배경·밑줄 없이 글자 자체를
/// 키워(18sp 굵게) 제목 아래의 "현재 위치 표지"처럼 보이게 하고, 옆의 아래쪽
/// 화살표로 "눌러서 고르는 값"임을 알린다(별도 "변경" 글자는 두지 않는다).
/// 글자색은 상태마다 달라, 진행 중·완료는 또렷하고 멈춤·중단은 가라앉는다.
/// 누르면 상태 선택 팝업이 열린다.
class ReadingStatusTile extends StatelessWidget {
  const ReadingStatusTile({
    super.key,
    required this.status,
    this.countLabel,
    required this.onTap,
  });

  final BookStatus status;

  /// 재독 횟수처럼 상태 옆에 작게 붙는 보조 문구(예: "2회독").
  final String? countLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    // 상태별 글자색. 완료는 브랜드색, 읽는 중·읽을 책은 진한 색, 멈춤·중단은
    // 점점 가라앉은 색으로 둔다.
    final text = switch (status) {
      BookStatus.finished => colors.accentForeground,
      BookStatus.reading || BookStatus.wantToRead => colors.textStrong,
      BookStatus.paused => colors.textBody,
      BookStatus.stopped => colors.textMuted,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            button: true,
            label: '독서 상태, ${status.label}, 눌러서 변경',
            onTap: onTap,
            excludeSemantics: true,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        status.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      PhosphorIconsRegular.caretDown,
                      size: 16,
                      color: colors.textBody,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (countLabel != null) ...[
          const SizedBox(width: 8),
          Text(
            countLabel!,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }
}
