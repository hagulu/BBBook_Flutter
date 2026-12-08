import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 카테고리 알약: 카테고리 색의 연한 면 위에 이름만 둔다(점·아이콘 없음). 책 기록
/// 상세 헤더와 읽는 중 목록이 같은 모양을 쓰도록 한 곳에 둔다.
///
/// 면은 옅은 페이지 배경 위에 카테고리 색 18%를 얹어 색을 고정한다 — 상세 헤더처럼
/// 표지가 번진 바탕 위에서도 알약 색이 일정하다. [color]가 없으면(색 목록을 아직 못
/// 읽었을 때) 중립 색을 쓴다. 글자색은 면 색과 무관하게 본문 토큰이라 어느 카테고리
/// 색에서도 읽히고, 이름이 길면 주어진 폭 안에서 한 줄로 말줄임한다. 누르는 버튼이
/// 아니다(설정용 선택 칩은 `book_category_field.dart`의 `_CategoryChip`).
class CategoryPill extends StatelessWidget {
  const CategoryPill({super.key, required this.label, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          (color ?? colors.controlInactive).withValues(alpha: 0.18),
          colors.pageBackground.withValues(alpha: 0.7),
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: colors.textBody,
        ),
      ),
    );
  }
}
