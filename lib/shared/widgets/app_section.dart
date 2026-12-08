import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 카드 없이 구역을 나누는 공통 제목 줄. "제목 + 옆으로 이어지는 가는 선"으로
/// 구역의 시작을 알리고, 선 오른쪽 끝에 읽기 전용 요약이나 진입 표시를 둘 수
/// 있다. 책 기록 정보 화면·읽는 중 목록·마이·독서 리포트가 같은 문법을 쓴다.
class AppSectionHeading extends StatelessWidget {
  const AppSectionHeading({
    super.key,
    required this.title,
    this.trailing,
    this.bottomSpacing = 6,
  });

  final String title;

  /// 제목 줄의 선 오른쪽 끝에 붙는 위젯(예: "18일 소요", 진입 화살표).
  final Widget? trailing;

  /// 제목 줄 아래 여백.
  final double bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final trailing = this.trailing;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomSpacing),
      // 글자를 크게 키워도 제목·오른쪽 위젯이 줄을 넘치지 않도록 각자 쓸 수 있는
      // 폭을 제한한다(제목은 말줄임). 선은 남는 폭을 채운다.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: trailing == null ? width : width * 0.5,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.textStrong,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Divider(height: 1, thickness: 1, color: colors.border),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width * 0.4),
                  child: trailing,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// 구역 안 행 사이의 옅은 구분선.
class AppRowDivider extends StatelessWidget {
  const AppRowDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      color: AppColors.of(context).border.withValues(alpha: 0.6),
    );
  }
}
