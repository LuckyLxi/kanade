part of 'search_page.dart';

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.color,
    required this.onPressed,
    this.iconColor,
    this.tooltip,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final Color color;
  final Color? iconColor;
  final String? tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: color,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox.square(
          dimension: size,
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// 搜索词胶囊。描边的是推荐词，实底的是最近搜索。
class _KeywordChip extends StatelessWidget {
  const _KeywordChip(
    this.text, {
    super.key,
    required this.onTap,
    this.outlined = false,
  });

  static const height = 34.0;
  static const padding = 14.0;
  static const style = TextStyle(fontSize: 13);

  final String text;
  final bool outlined;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: outlined ? Colors.transparent : scheme.surfaceContainer,
      shape: StadiumBorder(
        side: outlined
            ? BorderSide(color: scheme.surfaceContainerHighest)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: padding),
          child: SizedBox(
            height: height,
            child: Center(
              widthFactor: 1,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: scheme.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 最近搜索：超过一行时只显示第一行，行尾一个展开按钮；展开后按钮挪到最后变成收起。
class _HistoryChips extends StatefulWidget {
  const _HistoryChips(this.history, {required this.onTap});

  final List<String> history;
  final ValueChanged<String> onTap;

  @override
  State<_HistoryChips> createState() => _HistoryChipsState();
}

class _HistoryChipsState extends State<_HistoryChips> {
  static const _spacing = 8.0;
  static const _toggleWidth = _KeywordChip.height;
  static const _duration = Duration(milliseconds: 260);

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final widths = [
          for (final h in widget.history)
            ((TextPainter(
                      text: TextSpan(text: h, style: _KeywordChip.style),
                      textDirection: dir,
                      textScaler: scaler,
                      maxLines: 1,
                    )..layout()).width.ceilToDouble() +
                    _KeywordChip.padding * 2)
                .clamp(0.0, maxWidth),
        ];
        // 不带按钮时第一行放得下几个
        int fit(double reserve) {
          var x = 0.0;
          for (final (i, w) in widths.indexed) {
            final next = x == 0 ? w : x + _spacing + w;
            if (next > maxWidth - reserve) return i;
            x = next;
          }
          return widths.length;
        }

        final overflow = fit(0) < widths.length;
        // 收起时按钮放在第一行最后，后面的照样排在下面，只是被裁掉
        final firstRow = overflow ? fit(_toggleWidth + _spacing) : 0;
        final toggle = Tooltip(
          message: _expanded ? l.showLess : l.showMore,
          child: Material(
            color: scheme.surfaceContainer,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: SizedBox.square(
                dimension: _toggleWidth,
                child: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: _duration,
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        );
        final chips = [
          for (final h in widget.history)
            _KeywordChip(h, key: ValueKey(h), onTap: () => widget.onTap(h)),
        ];
        // 收起时 Wrap 只给一行高，下面几行溢出不裁；外面按动画中的高度裁，收起才是慢慢盖住而不是一下消失
        return ClipRect(
          child: AnimatedSize(
            duration: _duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: overflow && !_expanded
                    ? _KeywordChip.height
                    : double.infinity,
              ),
              child: Wrap(
                spacing: _spacing,
                runSpacing: _spacing,
                children: [
                  if (!overflow)
                    ...chips
                  else if (_expanded) ...[
                    ...chips,
                    toggle,
                  ] else ...[
                    ...chips.take(firstRow),
                    toggle,
                    ...chips.skip(firstRow),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
