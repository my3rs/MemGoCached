import 'package:flutter/widgets.dart';
import 'package:metro_ui/metro_ui.dart';

import '../../theme/metro_app_theme.dart';

/// Windows 8 Metro 风格扁平直角元信息徽章（支持大胆高饱和背景色）。
class MetaBadge extends StatelessWidget {
  const MetaBadge({
    super.key,
    required this.label,
    this.icon,
    this.mono = false,
    this.backgroundColor,
    this.foregroundColor,
  });

  final String label;
  final IconData? icon;
  final bool mono;
  final Color? backgroundColor;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? MetroAppTheme.surfaceElevated;
    final fg = foregroundColor ??
        (backgroundColor != null
            ? MetroColorScheme.tileForegroundFor(bg)
            : MetroAppTheme.textPrimary);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        border: backgroundColor == null
            ? Border.all(color: MetroAppTheme.borderSubtle)
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: mono
                ? MetroAppTheme.monoStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  )
                : TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
          ),
        ],
      ),
    );
  }
}
