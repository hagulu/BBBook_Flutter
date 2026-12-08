import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// 화면별로 너비를 정하는 책 썸네일의 공통 틀.
class BookThumbnailFrame extends StatelessWidget {
  const BookThumbnailFrame({super.key, required this.child});

  static const aspectRatio = 2 / 3;

  /// 모서리 반경은 실제 표지 너비의 10%를 쓴다.
  static BorderRadius borderRadiusForWidth(double width) =>
      BorderRadius.circular(width * 0.1);

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final radius = borderRadiusForWidth(constraints.maxWidth);
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: colors.shadowSoft,
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: colors.border.withValues(alpha: 0.65),
                ),
              ),
              child: ClipRRect(borderRadius: radius, child: child),
            ),
          );
        },
      ),
    );
  }
}
