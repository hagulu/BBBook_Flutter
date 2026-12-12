import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import 'reading_stats_reveal.dart';

/// [StatFigureRow] 한 칸의 내용.
class StatFigure {
  const StatFigure({
    required this.value,
    required this.label,
    this.unit,
    this.countTo,
    this.fractionDigits = 0,
  });

  /// 정수 [count]를 천 단위 쉼표로 표시하고 숫자 올라가는 애니메이션 대상으로
  /// 삼는다.
  StatFigure.count(int count, {required this.label, this.unit})
    : value = formatStatCount(count),
      countTo = count,
      fractionDigits = 0;

  final String value;
  final String label;

  /// 값 뒤에 작게 붙는 단위(권·p·개 등).
  final String? unit;

  /// [StatFigureRow.countUp]일 때 0부터 올라갈 목표 숫자. 없으면 [value]를
  /// 그대로 보여준다. 애니메이션이 끝나면 항상 [value]로 표시한다.
  final num? countTo;

  /// 올라가는 동안 보여줄 소수 자릿수. 0이면 천 단위 쉼표 정수로 표시한다.
  final int fractionDigits;
}

/// 정수를 천 단위 쉼표 문자열로 바꾼다.
String formatStatCount(int value) {
  final text = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

/// 숫자 몇 개를 한 줄에 나란히 보여주는 줄. 카드·아이콘 없이 큰 숫자와 단위,
/// 아래 작은 라벨만 두고 칸 사이를 가는 세로선으로 나눈다. 마이의 독서 리포트
/// 요약과 독서 리포트 화면의 요약·추가 지표가 같은 모양을 쓴다.
///
/// 값은 칸 폭을 넘으면(큰 글자·긴 분야 이름) 줄이지 않고 글자를 줄여 한 줄에
/// 맞춘다.
class StatFigureRow extends StatelessWidget {
  const StatFigureRow({
    super.key,
    required this.figures,
    this.valueSize = 20,
    this.countUp = false,
  });

  final List<StatFigure> figures;
  final double valueSize;

  /// 화면에 처음 보일 때 [StatFigure.countTo]가 있는 칸의 숫자를 0부터
  /// 빠르게 올려 보여준다.
  final bool countUp;

  @override
  Widget build(BuildContext context) {
    if (!countUp) return _buildRow(context, null);
    return ReadingStatsReveal(builder: _buildRow);
  }

  /// [revealed]가 null이면 숫자 애니메이션 없이 값을 그대로 보여준다.
  Widget _buildRow(BuildContext context, bool? revealed) {
    final border = AppColors.of(context).border;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < figures.length; i++) ...[
            if (i > 0) VerticalDivider(width: 1, thickness: 1, color: border),
            Expanded(
              // 동기화로 칸이 늘거나 줄어도 숫자 애니메이션 상태가 다른 지표로
              // 옮겨 가지 않도록 지표 이름으로 구분한다.
              key: ValueKey(figures[i].label),
              child: Padding(
                padding: EdgeInsets.only(
                  left: i == 0 ? 0 : 16,
                  right: i == figures.length - 1 ? 0 : 12,
                ),
                child: _Figure(
                  figure: figures[i],
                  valueSize: valueSize,
                  revealed: revealed,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.figure,
    required this.valueSize,
    required this.revealed,
  });

  final StatFigure figure;
  final double valueSize;
  final bool? revealed;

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
                _FigureValue(
                  figure: figure,
                  revealed: revealed,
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

/// 숫자 칸의 값. [revealed]가 정해져 있고 [StatFigure.countTo]가 있으면
/// 0에서 목표값까지 빠르게 올라갔다 감속하며 멈춘다.
class _FigureValue extends StatelessWidget {
  const _FigureValue({
    required this.figure,
    required this.revealed,
    required this.style,
  });

  final StatFigure figure;
  final bool? revealed;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final target = figure.countTo;
    final revealed = this.revealed;
    // "애니메이션 줄이기"가 켜져 있으면 0에서 시작하지 않고 값을 바로 보인다.
    if (target == null ||
        revealed == null ||
        MediaQuery.disableAnimationsOf(context)) {
      return Text(figure.value, maxLines: 1, style: style);
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: revealed ? target.toDouble() : 0),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutQuart,
      builder: (context, value, _) => Text(
        revealed && value == target ? figure.value : _format(value),
        maxLines: 1,
        style: style,
      ),
    );
  }

  String _format(double value) => figure.fractionDigits == 0
      ? formatStatCount(value.round())
      : value.toStringAsFixed(figure.fractionDigits);
}
