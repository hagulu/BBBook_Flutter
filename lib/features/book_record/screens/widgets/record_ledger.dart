import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// 책 기록 정보 탭의 구역 문법. 카드·그림자 없이 "제목 + 옆으로 이어지는 가는
/// 선"과 넉넉한 여백만으로 구역을 나눈다. 카드를 쓰지 않으면서도 구역이
/// 흐려지지 않게 하는 장치다. [divided]가 켜져 있으면 [children] 사이에 더
/// 옅은 구분선이 들어간다.
class RecordSection extends StatelessWidget {
  const RecordSection({
    super.key,
    required this.children,
    this.title,
    this.trailing,
    this.divided = true,
    this.topSpacing = 28,
  });

  final String? title;

  /// 제목 줄의 선 오른쪽 끝에 붙는 읽기 전용 요약(예: 독서 기간의 "18일 소요").
  final Widget? trailing;
  final List<Widget> children;
  final bool divided;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final heading = title;
    return Padding(
      padding: EdgeInsets.only(top: topSpacing),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      heading,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.textStrong,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.border,
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 12),
                    trailing!,
                  ],
                ],
              ),
            ),
          for (var i = 0; i < children.length; i++) ...[
            if (divided && i > 0) const RecordRowDivider(),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 구역 안 행 사이의 옅은 구분선.
class RecordRowDivider extends StatelessWidget {
  const RecordRowDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      color: AppColors.of(context).border.withValues(alpha: 0.6),
    );
  }
}

/// 왼쪽 라벨 / 오른쪽 값 한 줄. 값이 없으면 같은 자리에 브랜드색 안내 문구를
/// 두어 "눌러서 채우는 곳"임을 알린다 — 별도 화살표 아이콘은 쓰지 않는다.
class RecordLedgerRow extends StatelessWidget {
  const RecordLedgerRow({
    super.key,
    required this.label,
    required this.onTap,
    this.value,
    this.secondary,
    this.valueLeading,
    this.placeholder = '선택하기',
  });

  final String label;
  final VoidCallback onTap;

  /// null이면 아직 값이 없다는 뜻이라 [placeholder]를 보여준다.
  final String? value;

  /// 값 뒤에 옅게 이어 붙는 부가 정보(예: 전자책의 플랫폼 이름).
  final String? secondary;

  /// 값 앞에 붙는 작은 표식(예: 난이도 색 점).
  final Widget? valueLeading;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final currentValue = value;
    return Semantics(
      button: true,
      label: currentValue == null
          ? '$label, 미설정'
          : '$label, $currentValue${secondary == null ? '' : ', $secondary'}',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: currentValue == null
                        ? Text(
                            placeholder,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.accentForeground,
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (valueLeading != null) ...[
                                valueLeading!,
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text.rich(
                                  TextSpan(
                                    text: currentValue,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textStrong,
                                    ),
                                    children: [
                                      if (secondary != null)
                                        TextSpan(
                                          text: ' · $secondary',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                            color: colors.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                  textAlign: TextAlign.end,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [RecordFacts] 한 칸.
class RecordFact {
  const RecordFact({
    required this.label,
    required this.onTap,
    this.value,
    this.secondary,
    this.leading,
    this.placeholder = '선택하기',
    this.maxLines = 1,
  });

  final String label;
  final VoidCallback onTap;

  /// null이면 아직 값이 없다는 뜻이라 [placeholder]를 브랜드색으로 보여준다.
  final String? value;

  /// 값이 차지할 최대 줄 수(직접 입력한 긴 값만 늘린다).
  final int maxLines;

  /// 값 아래에 옅게 붙는 부가 정보(예: 전자책의 플랫폼 이름).
  final String? secondary;

  /// 값 앞에 붙는 작은 표식(예: 난이도 색 점).
  final Widget? leading;
  final String placeholder;
}

/// 라벨(위) / 값(아래)을 한 줄에 나란히 놓는 사실 줄. 같은 무게의 짧은 값 몇
/// 개(책 유형·난이도·알게 된 경로)를 행 여러 줄 대신 한눈에 읽히게 모은다.
class RecordFacts extends StatelessWidget {
  const RecordFacts({super.key, required this.facts});

  final List<RecordFact> facts;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < facts.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _FactCell(fact: facts[i])),
          ],
        ],
      ),
    );
  }
}

class _FactCell extends StatelessWidget {
  const _FactCell({required this.fact});

  final RecordFact fact;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final value = fact.value;
    return Semantics(
      button: true,
      label: value == null
          ? '${fact.label}, 미설정'
          : '${fact.label}, $value${fact.secondary == null ? '' : ', ${fact.secondary}'}',
      onTap: fact.onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: fact.onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fact.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                if (value == null)
                  Text(
                    fact.placeholder,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.accentForeground,
                    ),
                  )
                else
                  Row(
                    children: [
                      if (fact.leading != null) ...[
                        fact.leading!,
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            text: value,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w600,
                              color: colors.textStrong,
                            ),
                            children: [
                              // 플랫폼처럼 값에 딸린 정보는 한 줄을 따로 차지하지
                              // 않고 값 뒤에 작게 붙인다.
                              if (fact.secondary != null)
                                TextSpan(
                                  text: ' · ${fact.secondary}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textMuted.withValues(
                                      alpha: 0.8,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          maxLines: fact.maxLines,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
