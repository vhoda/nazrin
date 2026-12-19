import 'dart:async';

import 'package:material_ui/material_ui.dart';

class TopToast {
  TopToast._();

  static OverlayEntry? _entry;
  static Timer? _timer;
  static final ValueNotifier<String> _message = ValueNotifier('');

  static void show(
    BuildContext context, {
    required String message,
    bool isError = true,
  }) {
    _present(
      context,
      message: message,
      isError: isError,
      progress: false,
      autoHide: const Duration(seconds: 4),
      compact: false,
    );
  }

  /// Compact live status (desktop play-all). Stays until [hide] / replace.
  static void showProgress(
    BuildContext context, {
    required String message,
  }) {
    _present(
      context,
      message: message,
      isError: false,
      progress: true,
      autoHide: null,
      compact: true,
    );
  }

  static void update(String message) {
    if (_entry == null) return;
    _message.value = message;
  }

  static void hide() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }

  static void _present(
    BuildContext context, {
    required String message,
    required bool isError,
    required bool progress,
    required Duration? autoHide,
    required bool compact,
  }) {
    hide();
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _message.value = message;
    final scheme = Theme.of(context).colorScheme;
    _entry = OverlayEntry(
      builder: (context) {
        final top = MediaQuery.paddingOf(context).top + (compact ? 8 : 10);
        return Positioned(
          top: top,
          left: compact ? null : 16,
          right: 16,
          child: Material(
            color: Colors.transparent,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) {
                return Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, (1 - value) * -12),
                    child: child,
                  ),
                );
              },
              child: Align(
                alignment: compact ? Alignment.topRight : Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: compact ? 280 : double.infinity,
                  ),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 12 : 14,
                      vertical: compact ? 8 : 12,
                    ),
                    decoration: BoxDecoration(
                      color: isError
                          ? scheme.errorContainer
                          : scheme.inverseSurface,
                      borderRadius: BorderRadius.circular(compact ? 12 : 16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: compact ? 12 : 18,
                          offset: Offset(0, compact ? 4 : 8),
                        ),
                      ],
                    ),
                    child: ValueListenableBuilder<String>(
                      valueListenable: _message,
                      builder: (context, text, _) {
                        return Row(
                          mainAxisSize:
                              compact ? MainAxisSize.min : MainAxisSize.max,
                          children: [
                            if (progress)
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: scheme.onInverseSurface,
                                ),
                              )
                            else
                              Icon(
                                isError
                                    ? Icons.error_outline_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: compact ? 18 : 24,
                                color: isError
                                    ? scheme.onErrorContainer
                                    : scheme.onInverseSurface,
                              ),
                            SizedBox(width: compact ? 8 : 10),
                            Flexible(
                              child: Text(
                                text,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      color: isError
                                          ? scheme.onErrorContainer
                                          : scheme.onInverseSurface,
                                      fontWeight: FontWeight.w600,
                                      fontSize: compact ? 13 : null,
                                    ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
    if (autoHide != null) {
      _timer = Timer(autoHide, hide);
    }
  }
}
