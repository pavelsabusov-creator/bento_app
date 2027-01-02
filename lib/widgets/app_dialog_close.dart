import 'package:flutter/material.dart';

/// Крестик закрытия для модальных окон приложения.
class AppDialogCloseButton extends StatelessWidget {
  final Color color;
  final double size;
  final double iconSize;
  final VoidCallback? onPressed;

  const AppDialogCloseButton({
    super.key,
    this.color = Colors.black54,
    this.size = 32,
    this.iconSize = 20,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      icon: Icon(Icons.close, color: color, size: iconSize),
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    );
  }
}

/// Накладывает крестик в правый верхний угол содержимого модального окна.
class AppDialogCloseOverlay extends StatelessWidget {
  final Widget child;
  final Color color;

  const AppDialogCloseOverlay({
    super.key,
    required this.child,
    this.color = Colors.black54,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned(
          top: 4,
          right: 4,
          child: AppDialogCloseButton(color: color),
        ),
      ],
    );
  }
}

/// AlertDialog с обязательным крестиком закрытия.
class AppAlertDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final ShapeBorder? shape;
  final Color? backgroundColor;
  final EdgeInsets? insetPadding;
  final EdgeInsetsGeometry? titlePadding;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsetsGeometry? actionsPadding;
  final bool scrollable;
  final double? elevation;

  const AppAlertDialog({
    super.key,
    this.title,
    this.content,
    this.actions,
    this.shape,
    this.backgroundColor,
    this.insetPadding,
    this.titlePadding,
    this.contentPadding,
    this.actionsPadding,
    this.scrollable = false,
    this.elevation,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: shape ??
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: backgroundColor,
      insetPadding: insetPadding,
      titlePadding: titlePadding,
      contentPadding: contentPadding,
      actionsPadding: actionsPadding,
      scrollable: scrollable,
      elevation: elevation,
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: title ?? const SizedBox.shrink()),
          const AppDialogCloseButton(),
        ],
      ),
      content: content,
      actions: actions,
    );
  }
}
