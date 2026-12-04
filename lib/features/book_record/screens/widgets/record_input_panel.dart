import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// 바텀시트 안의 글 입력 영역. 기본 필드의 납작한 필 대신, 옅은 면 위에 글자만
/// 올려 "쓰는 자리"처럼 보이게 하고(테두리·밑줄·내부 카운터 없음), 포커스를 얻으면
/// 면 가장자리에 브랜드색 선이 살짝 켜진다. 글자 수는 오른쪽 아래에 `n / 최대`로
/// 조용히 보여준다.
class RecordInputPanel extends StatefulWidget {
  const RecordInputPanel({
    super.key,
    required this.controller,
    required this.hintText,
    required this.maxLength,
    this.focusNode,
    this.autofocus = false,
    this.minLines = 1,
    this.maxLines = 1,
    this.textInputAction,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hintText;
  final int maxLength;
  final FocusNode? focusNode;
  final bool autofocus;
  final int minLines;
  final int maxLines;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  State<RecordInputPanel> createState() => _RecordInputPanelState();
}

class _RecordInputPanelState extends State<RecordInputPanel> {
  FocusNode? _ownedFocus;

  FocusNode get _focus => widget.focusNode ?? (_ownedFocus ??= FocusNode());

  @override
  void dispose() {
    _ownedFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final focus = _focus;
    final textStyle = TextStyle(
      fontSize: 16,
      height: widget.maxLines > 1 ? 1.55 : 1.4,
      color: colors.textStrong,
    );
    final field = TextField(
      controller: widget.controller,
      focusNode: focus,
      autofocus: widget.autofocus,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      maxLength: widget.maxLength,
      textInputAction: widget.textInputAction,
      onSubmitted: widget.onSubmitted,
      cursorColor: colors.accentForeground,
      style: textStyle,
      // 테마의 필 배경·테두리를 모두 끄고 글자만 남긴다(바깥 면이 그 역할).
      decoration: InputDecoration(
        isCollapsed: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        counterText: '',
        hintText: widget.hintText,
        hintStyle: textStyle.copyWith(color: colors.textMuted),
      ),
    );

    return AnimatedBuilder(
      animation: focus,
      builder: (context, child) {
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: focus.hasFocus
                  ? colors.accentForeground
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: child,
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field,
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: widget.controller,
              builder: (context, value, _) => Text(
                '${value.text.characters.length} / ${widget.maxLength}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
