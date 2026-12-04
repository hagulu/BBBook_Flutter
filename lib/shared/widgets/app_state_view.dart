import 'package:flutter/material.dart';

import '../../core/network/api_error_kind.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_theme.dart';

/// 빈 목록·불러오기 실패·연결 문제 같은 "내용이 없는 화면"의 공통 표현.
///
/// 일러스트나 아이콘 없이 짧은 색 선 · 제목 · 한 줄 설명 · 버튼만으로 말한다.
/// 색 선이 상태의 성격을 알려 준다(오류는 오류 색, 그 밖에는 브랜드색).
/// 블록은 화면 가운데에 두되 글은 왼쪽 정렬이라 템플릿처럼 보이지 않는다.
///
/// 부모가 위치를 정한다: 목록에서는 [SliverFillRemaining]이나 스크롤 가능한
/// 영역 안에 두어 당겨서 새로고침이 계속 동작하게 하고, 시트·인라인 구역에서는
/// [compact]를 켠다.
class AppStateView extends StatelessWidget {
  const AppStateView({
    super.key,
    required this.title,
    this.description,
    this.actionLabel,
    this.onAction,
    this.isError = false,
    this.compact = false,
  });

  /// 목록이 비었을 때(처음 쓰는 경우, 조건에 맞는 항목이 없는 경우 모두).
  const AppStateView.empty({
    super.key,
    required this.title,
    this.description,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  }) : isError = false;

  /// 불러오기 실패. [error]로 연결 문제·서버 문제·없는 내용·권한 없음을
  /// 가려 문구를 고른다. [title]을 주면 일반 실패일 때만 그 제목을 쓴다(대상
  /// 이름이 들어간 문구를 살리기 위해서다). [onRetry]가 있으면 "다시 시도"
  /// 버튼이 붙는다 — 없는 내용·권한 없음에는 다시 시도해도 소용이 없어
  /// 붙이지 않는다.
  factory AppStateView.error({
    Key? key,
    Object? error,
    String? title,
    VoidCallback? onRetry,
    bool compact = false,
  }) {
    final kind = classifyApiError(error);
    final sanction =
        error is ApiException && error.errorCode == 'USER_SANCTIONED';
    final (String defaultTitle, String description) = switch (kind) {
      ApiErrorKind.network => ('연결이 원활하지 않아요', '인터넷 연결을 확인한 뒤 다시 시도해 주세요.'),
      ApiErrorKind.server => ('서버에 문제가 생겼어요', '잠시 후 다시 시도해 주세요.'),
      ApiErrorKind.notFound => ('찾을 수 없어요', '삭제되었거나 더 이상 볼 수 없는 내용이에요.'),
      ApiErrorKind.forbidden when sanction => ('지금은 이용할 수 없어요', error.message),
      ApiErrorKind.forbidden => ('볼 수 없는 내용이에요', '이 내용을 볼 권한이 없어요.'),
      ApiErrorKind.generic => ('불러오지 못했어요', '잠시 후 다시 시도해 주세요.'),
    };
    final retryable =
        kind != ApiErrorKind.notFound && kind != ApiErrorKind.forbidden;
    return AppStateView(
      key: key,
      title: kind == ApiErrorKind.generic && title != null
          ? softenStateTitle(title)
          : defaultTitle,
      description: description,
      actionLabel: retryable && onRetry != null ? '다시 시도' : null,
      onAction: retryable ? onRetry : null,
      isError: true,
      compact: compact,
    );
  }

  final String title;
  final String? description;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// 색 선을 오류 색으로 칠한다.
  final bool isError;

  /// 시트·인라인 구역용 작은 규격. 가운데 정렬 여백과 입장 모션이 없다.
  final bool compact;

  /// 기존 문구("…하지 못했습니다.")를 새 화면 제목 톤("…하지 못했어요")으로
  /// 맞춘다. 마침표를 떼고 끝의 "습니다"만 "어요"로 바꾼다.
  static String softenStateTitle(String text) {
    var result = text.trim();
    if (result.endsWith('.')) result = result.substring(0, result.length - 1);
    if (result.endsWith('습니다')) {
      result = '${result.substring(0, result.length - 3)}어요';
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ruleColor = isError ? colors.error : colors.accentForeground;
    final hasAction = actionLabel != null && onAction != null;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: compact ? 18 : 24,
          height: 2,
          decoration: BoxDecoration(
            color: ruleColor,
            borderRadius: BorderRadius.circular(1),
          ),
        ),
        SizedBox(height: compact ? 10 : 14),
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: compact ? 15 : 18,
              height: 1.35,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: colors.textStrong,
            ),
          ),
        ),
        if (description != null) ...[
          SizedBox(height: compact ? 4 : 6),
          Text(
            description!,
            style: TextStyle(
              fontSize: compact ? 12.5 : 13.5,
              height: 1.6,
              color: colors.textMuted,
            ),
          ),
        ],
        if (hasAction) ...[
          SizedBox(height: compact ? 6 : 18),
          compact
              ? _TextAction(label: actionLabel!, onTap: onAction!)
              : _PillAction(label: actionLabel!, onTap: onAction!),
        ],
      ],
    );

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Align(alignment: Alignment.centerLeft, child: content),
      );
    }

    final block = Padding(
      // 시선이 가운데보다 살짝 위에 머물도록 아래 여백을 더 둔다.
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 56),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 304),
        child: content,
      ),
    );
    final animate = !MediaQuery.disableAnimationsOf(context);
    return Center(
      child: animate
          ? TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, (1 - value) * 6),
                  child: child,
                ),
              ),
              child: block,
            )
          : block,
    );
  }
}

/// 스크롤 가능한 영역 가득 [child]를 놓는다. 빈 화면·오류 화면에서도 당겨서
/// 새로고침이 계속 동작해야 하는 목록(RefreshIndicator 아래)에서 쓴다.
class AppStateScroll extends StatelessWidget {
  const AppStateScroll({super.key, required this.child, this.controller});

  final Widget child;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height * 0.6;
        return ListView(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [SizedBox(height: height, child: child)],
        );
      },
    );
  }
}

/// 주 동작 버튼. 기존 브랜드 채움색의 알약 모양이고 그림자·아이콘이 없다.
class _PillAction extends StatelessWidget {
  const _PillAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Material(
      color: colors.accentFill,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.textStrong,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 작은 규격의 동작. 글자만 쓰고 탭 영역은 44dp를 채운다.
class _TextAction extends StatelessWidget {
  const _TextAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Center(
          widthFactor: 1,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.of(context).accentForeground,
            ),
          ),
        ),
      ),
    );
  }
}
