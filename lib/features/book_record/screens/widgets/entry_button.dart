import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../../core/theme/app_theme.dart';

/// 독자평·독후감·토론 같은 커뮤니티 목록으로 들어가는 메뉴 한 줄.
///
/// 카드·원형 아이콘 없이 이름(+ 한 줄 설명)과 개수만으로 구성한다. 개수가
/// 이 메뉴에서 가장 중요한 정보라 가장 크게 보여주고, 누르면 이동한다는
/// 표시는 오른쪽 끝의 작은 화살표 하나로만 한다.
///
/// 기본은 전체 폭 한 줄이고, [stacked]를 켜면 폭의 절반만 쓰는 두 칸 배치용
/// 세로 구성(이름 위, 개수 아래)이 된다.
class EntryButton extends StatelessWidget {
  const EntryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.description,
    this.count,
    this.rating,
    this.stacked = false,
    this.padding,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback onTap;

  /// 스크린 리더가 읽을 이름. 없으면 이름과 개수·별점으로 만든다(예: 화면
  /// 구역 제목이 맥락을 주지 못해 "내가 작성한 …"처럼 풀어 읽어야 할 때).
  final String? semanticsLabel;

  /// 이름 아래의 짧은 설명. 전체 폭 한 줄 구성에서만 보인다.
  final String? description;

  /// 진입 대상 콘텐츠 개수. null이면 표시하지 않는다(0은 옅게 표시).
  final int? count;

  /// 독자평 평균 별점(0.0~5.0). null이면 표시하지 않는다.
  final double? rating;

  /// 두 칸 배치용 세로 구성.
  final bool stacked;

  /// 기본 패딩 대신 쓸 안쪽 여백(두 칸 배치에서 가운데 선 쪽 여백을 맞출 때).
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final countLabel = count == null ? '' : ', $count개';
    final ratingLabel = rating == null
        ? ''
        : ', 평균 별점 ${rating!.toStringAsFixed(1)}';
    return Semantics(
      button: true,
      label: semanticsLabel ?? '$label$countLabel$ratingLabel',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding ?? EdgeInsets.symmetric(vertical: stacked ? 14 : 16),
          child: stacked ? _buildStacked(context) : _buildRow(context),
        ),
      ),
    );
  }

  Widget _buildRow(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: colors.textStrong,
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: 3),
                Text(
                  description!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.textMuted),
                ),
              ],
            ],
          ),
        ),
        if (rating != null) ...[
          const SizedBox(width: 12),
          _RatingLabel(rating: rating!),
        ],
        if (count != null) ...[
          const SizedBox(width: 12),
          _CountText(count: count!, size: 20),
        ],
        const SizedBox(width: 10),
        Icon(
          PhosphorIconsRegular.caretRight,
          size: 14,
          color: colors.controlInactive,
        ),
      ],
    );
  }

  Widget _buildStacked(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 좁은 칸·큰 글자에서는 말줄임 대신 글자를 줄여 이름이 끝까지 보이게 한다.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: colors.textMuted,
            ),
          ),
        ),
        const SizedBox(height: 4),
        // 개수가 늦게 도착해도 아래 내용이 밀리지 않도록 높이를 미리 잡는다(큰
        // 글자 배율을 따라 키워 숫자가 잘리지 않게 한다).
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(26),
          child: Align(
            alignment: Alignment.centerLeft,
            child: count == null ? null : _CountText(count: count!, size: 22),
          ),
        ),
      ],
    );
  }
}

class _CountText extends StatelessWidget {
  const _CountText({required this.count, required this.size});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Text(
      '$count',
      style: TextStyle(
        fontSize: size,
        height: 1.1,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        // 0건은 "비어 있음"이라 옅게 둬 개수가 있는 메뉴가 먼저 읽히게 한다.
        color: count == 0 ? colors.controlInactive : colors.textStrong,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _RatingLabel extends StatelessWidget {
  const _RatingLabel({required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(PhosphorIconsFill.star, size: 13, color: colors.accentGraphic),
        const SizedBox(width: 3),
        Text(
          rating.toStringAsFixed(1),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colors.textBody,
          ),
        ),
      ],
    );
  }
}
