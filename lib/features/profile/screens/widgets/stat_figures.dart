import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// [StatFigureRow] 한 칸의 내용.
class StatFigure {
  const StatFigure({required this.value, required this.label, this.unit});

  final String value;
  final String label;

  /// 값 뒤에 작게 붙는 단위(권·p·개 등).
  final String? unit;
}

/// 숫자 몇 개를 한 줄에 나란히 보여주는 줄. 카드·아이콘 없이 큰 숫자와 단위,
/// 아래 작은 라벨만 두고 칸 사이를 가는 세로선으로 나눈다. 마이의 독서 리포트
/// 요약과 독서 리포트 화면의 요약·추가 지표가 같은 모양을 쓴다.
///
/// 값은 칸 폭을 넘으면(큰 글자·긴 분야 이름) 줄이지 않고 글자를 줄여 한 줄에
/// 맞춘다.
class StatFigureRow extends StatelessWidget {
  const StatFigureRow({super.key, required this.figures, this.valueSize = 20});

  final List<StatFigure> figures;
  final double valueSize;

  @override
  Widget build(BuildContext context) {
    final border = AppColors.of(context).border;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < figures.length; i++) ...[
            if (i > 0) VerticalDivider(width: 1, thickness: 1, color: border),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  left: i == 0 ? 0 : 16,
                  right: i == figures.length - 1 ? 0 : 12,
                ),
                child: _Figure(figure: figures[i], valueSize: valueSize),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.figure, required this.valueSize});

  final StatFigure figure;
  final double valueSize;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final unit = figure.unit;
    return Semantics(
      container: true,
      label: '${figure.label} ${figure.value}${unit ?? ''}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  figure.value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: valueSize,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: colors.textStrong,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (unit != null) ...[
                  const SizedBox(width: 2),
                  Text(
                    unit,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            figure.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}
