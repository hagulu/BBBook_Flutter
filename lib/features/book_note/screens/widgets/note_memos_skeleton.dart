import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../shared/widgets/app_skeleton.dart';

/// 노트 메모 타임라인(타입 라벨 + 본문 몇 줄)의 Skeleton 내용. 노트 상세와
/// 독후감용 메모 선택 시트가 함께 쓴다. 호스트([AppSkeleton]/[AppSkeletonBody])
/// 아래에서 쓴다.
class NoteMemosSkeleton extends StatelessWidget {
  const NoteMemosSkeleton({super.key, this.count = 1});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) Divider(height: 1, color: AppColors.of(context).border),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSkeletonLine(width: 56, height: 16),
                SizedBox(height: 10),
                AppSkeletonParagraph(lines: 3, lineHeight: 14, spacing: 8),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
