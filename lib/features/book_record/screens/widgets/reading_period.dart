import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// 독서 기간(시작일·완독일). 날짜마다 라벨(위)과 값(아래)이고, 비어 있으면 같은
/// 자리에 브랜드색 안내 문구를 둔다. 완독일은 완독 상태에서만 의미가 있어
/// [showFinishedAt]이 false면 시작일만 보여준다(빈 칸을 남기지 않는다).
///
/// 시작일(왼쪽)과 완독일(오른쪽 끝) 사이 한가운데에, 날짜 글자 높이에 맞춘 짧고
/// 옅은 가로선(64dp)이 놓여 기간의 처음과 끝을 잇는다. 걸린 기간은 그 선 바로
/// 위에 `18일`처럼 가볍게 얹는다. 두 날짜와 선이 한 줄에 안 들어갈
/// 만큼 좁거나 글자가 크면 선 없이 세로로 쌓고 `18일`은 날짜 아래에 둔다.
///
/// 아직 읽는 중이라 완독일 칸이 없을 때는([showFinishedAt]이 false) 완독일 자리에
/// `12일째`를 둬 시작일부터 오늘까지의 날수를 보여준다. 같은 위치·같은
/// 선으로 이어져 완독하면 그 자리가 완독일로 바뀌는 모양이 된다. [elapsedDays]가
/// 없으면(시작일 미설정 등) 시작일만 보인다.
class ReadingPeriod extends StatelessWidget {
  const ReadingPeriod({
    super.key,
    required this.startedAt,
    required this.onTapStartedAt,
    this.finishedAt,
    this.onTapFinishedAt,
    this.showFinishedAt = true,
    this.elapsedDays,
  });

  final DateTime? startedAt;
  final VoidCallback onTapStartedAt;
  final DateTime? finishedAt;
  final VoidCallback? onTapFinishedAt;
  final bool showFinishedAt;

  /// 읽는 중인 책이 시작일부터 며칠째인지([daysSince]). 완독일 칸을 보이지 않을 때만
  /// 쓰인다.
  final int? elapsedDays;

  /// 시작일부터 오늘까지의 날수(시작일 당일이 1일째). 시작일이 없거나 오늘보다
  /// 뒤(아직 시작 전)면 null이다. 일광 절약 시간에 하루가 어긋나지 않도록 날짜만
  /// UTC로 옮겨 센다. [now]는 테스트용이다.
  static int? daysSince(DateTime? startedAt, {DateTime? now}) {
    if (startedAt == null) return null;
    final today = now ?? DateTime.now();
    final start = DateTime.utc(startedAt.year, startedAt.month, startedAt.day);
    final current = DateTime.utc(today.year, today.month, today.day);
    if (current.isBefore(start)) return null;
    return current.difference(start).inDays + 1;
  }

  /// 시작일부터 완독일까지의 일수(시작일 당일 포함). 두 날짜가 모두 있고
  /// 순서가 맞을 때만 값을 돌려준다. 일광 절약 시간 전환일이 끼어도 하루가
  /// 어긋나지 않도록([daysSince]와 같이) 날짜만 UTC로 옮겨 센다.
  static int? daysBetween(DateTime? startedAt, DateTime? finishedAt) {
    if (startedAt == null || finishedAt == null) return null;
    final start = DateTime.utc(startedAt.year, startedAt.month, startedAt.day);
    final end = DateTime.utc(finishedAt.year, finishedAt.month, finishedAt.day);
    if (end.isBefore(start)) return null;
    return end.difference(start).inDays + 1;
  }

  @override
  Widget build(BuildContext context) {
    final start = _DateColumn(
      label: '시작일',
      date: startedAt,
      onTap: onTapStartedAt,
    );
    final ongoingDays = showFinishedAt ? null : elapsedDays;
    if (!showFinishedAt && ongoingDays == null) return start;
    final Widget end = showFinishedAt
        ? _DateColumn(label: '완독일', date: finishedAt, onTap: onTapFinishedAt!)
        : _OngoingColumn(days: ongoingDays!);
    final fontPx = MediaQuery.textScalerOf(context).scale(16);
    // 읽는 중에는 걸린 기간이 아직 정해지지 않아 선 위에 얹을 값이 없다.
    final days = showFinishedAt ? daysBetween(startedAt, finishedAt) : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 날짜(약 6.3em) 둘과 선(양옆 여백 포함 약 88dp)이 한 줄에 들어가는지
        // 글자 크기로 어림한다.
        if (constraints.maxWidth - _endInset < 2 * 6.3 * fontPx + 88) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              start,
              end,
              if (days != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '$days일',
                    style: _daysStyle(AppColors.of(context)),
                  ),
                ),
            ],
          );
        }
        // 완독일이 화면 오른쪽 끝에 붙어 보이지 않게 오른쪽을 조금 안쪽으로 둔다.
        return Padding(
          padding: const EdgeInsets.only(right: _endInset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              start,
              Expanded(child: _PeriodConnector(days: days)),
              end,
            ],
          ),
        );
      },
    );
  }
}

/// 완독일 오른쪽 안쪽 여백(dp).
const double _endInset = 16;

TextStyle _labelStyle(AppPalette colors) => TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w500,
  color: colors.textMuted,
);

/// 걸린 기간(`18일`). 날짜 값보다 한참 가볍게(보통 굵기, 작은 크기, 흐린 색).
TextStyle _daysStyle(AppPalette colors) => TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w400,
  color: colors.textMuted,
  fontFeatures: const [FontFeature.tabularFigures()],
);

TextStyle _valueStyle(AppPalette colors) => TextStyle(
  fontSize: 16,
  height: 1.25,
  fontWeight: FontWeight.w600,
  color: colors.textStrong,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// 두 날짜 사이 가운데에 놓이는 짧은 가로선과 그 위의 걸린 기간. 날짜 열과 같은
/// 위·라벨·값 높이를 글자로 맞춰(걸린 기간이 있으면 라벨 줄 자리에 보이고, 없으면
/// 보이지 않는 글자), 선이 정확히 날짜 값 글자의 세로 가운데에 놓인다.
class _PeriodConnector extends StatelessWidget {
  const _PeriodConnector({required this.days});

  final int? days;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = this.days;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Column(
        children: [
          // 날짜 열의 라벨 줄 높이만 맞추는 보이지 않는 글자.
          ExcludeSemantics(
            child: Opacity(
              opacity: 0,
              child: Text('시', style: _labelStyle(colors)),
            ),
          ),
          const SizedBox(height: 2),
          Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // 선은 장식이라 스크린리더에서는 숨긴다.
              ExcludeSemantics(
                child: Opacity(
                  opacity: 0,
                  child: Text('0', style: _valueStyle(colors)),
                ),
              ),
              ExcludeSemantics(
                child: SizedBox(
                  width: 64,
                  height: 1,
                  child: ColoredBox(color: colors.border),
                ),
              ),
              // 걸린 기간은 선 바로 위(글자 아래끝이 선에서 5dp)에 붙인다. 글자
              // 높이의 절반만큼 위로 올린 뒤 5dp 더 올려 높이를 몰라도 간격이
              // 일정하다.
              if (days != null)
                Transform.translate(
                  offset: const Offset(0, -5),
                  child: FractionalTranslation(
                    translation: const Offset(0, -0.5),
                    child: Text(
                      '$days일',
                      softWrap: false,
                      style: _daysStyle(colors),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 완독일 자리에 놓이는 "12일째". 라벨 없이 값만 보이지만, 날짜 열과 같은 라벨 줄
/// 높이를 보이지 않는 글자로 맞춰 값이 시작일 값·연결선과 같은 높이에 놓인다. 누르는
/// 곳이 아니라서 버튼이 아닌 글로만 읽힌다. 지금 진행 중인 값이 한눈에 들어오도록 숫자는
/// 크고 진하게(20sp·w700·본문 글자색), "일째"는 "시작일"·"책 유형" 같은 라벨과 같은
/// 스타일(12sp·보통 두께·흐린 회색)로 두어 숫자가 먼저 읽히게 한다. 숫자가 날짜(16sp)보다 커서 글자 높이가 더 내려가므로, 두 글자의
/// 기준선이 같도록 4dp 위로 올려 그린다.
class _OngoingColumn extends StatelessWidget {
  const _OngoingColumn({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final numberStyle = _valueStyle(colors).copyWith(
      fontSize: 20,
      color: colors.textStrong,
      fontWeight: FontWeight.w700,
    );
    // "일째"는 "시작일"·"책 유형" 같은 라벨과 같은 글자 스타일(12sp·보통 두께·흐린 회색)이다.
    final unitStyle = _labelStyle(colors);
    return Semantics(
      label: '독서 $days일째',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52, minWidth: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 날짜 열의 라벨 줄 높이만 맞추는 보이지 않는 글자.
              Opacity(opacity: 0, child: Text('시', style: _labelStyle(colors))),
              const SizedBox(height: 2),
              Transform.translate(
                offset: const Offset(0, -4),
                child: Text.rich(
                  TextSpan(
                    text: '$days',
                    style: numberStyle,
                    // 숫자와 "일째" 사이를 살짝 띄운다(줄이 바뀌어도 둘이 떨어지지 않게 줄바꿈 없는 공백).
                    children: [TextSpan(text: '\u00A0일째', style: unitStyle)],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateColumn extends StatelessWidget {
  const _DateColumn({
    required this.label,
    required this.date,
    required this.onTap,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final currentDate = date;
    return Semantics(
      button: true,
      label: currentDate == null
          ? '$label, 미설정'
          : '$label, ${_format(currentDate)}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52, minWidth: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: _labelStyle(colors)),
                const SizedBox(height: 2),
                Text(
                  currentDate == null ? '날짜 선택' : _format(currentDate),
                  style: currentDate == null
                      ? _valueStyle(
                          colors,
                        ).copyWith(fontSize: 14, color: colors.accentForeground)
                      : _valueStyle(colors),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _format(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}.$month.$day';
  }
}
