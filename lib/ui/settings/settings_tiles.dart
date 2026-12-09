part of 'settings_page.dart';

Future<bool> _confirm(
  BuildContext context,
  String text,
  String action, {
  required IconData icon,
  bool danger = false,
}) async {
  final l = AppLocalizations.of(context);
  final ok = await showKanadeDialog<bool>(
    context,
    builder: (context) => KanadeDialog(
      icon: icon,
      danger: danger,
      title: text,
      actions: [
        KanadeDialogAction(
          label: action,
          primary: true,
          danger: danger,
          onPressed: () => Navigator.of(context).pop(true),
        ),
        KanadeDialogAction(
          label: l.cancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ],
    ),
  );
  return ok ?? false;
}

String _colorName(AppLocalizations l, int color) =>
    switch (lyricsColors.indexOf(color)) {
      0 => l.colorLime,
      1 => l.colorWhite,
      2 => l.colorBlue,
      3 => l.colorPink,
      4 => l.colorOrange,
      5 => l.colorPurple,
      _ => '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    };

/// 颜色选项平时的样子：色块、颜色名加箭头。
class _ColorValue extends StatelessWidget {
  const _ColorValue(this.color, this.name);

  final int color;
  final String name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: Color(color),
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outlineVariant),
          ),
        ),
        const SizedBox(width: 8),
        _Value(name),
      ],
    );
  }
}

/// 设置项的值，点开是上游的玻璃菜单，当前值打勾。
class _Menu<T> extends StatefulWidget {
  const _Menu({
    super.key,
    required this.title,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
    required this.child,
  });

  final String title;
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;
  final Widget child;

  @override
  State<_Menu<T>> createState() => _MenuState<T>();
}

class _MenuState<T> extends State<_Menu<T>> {
  final _controller = GlassMenuController();

  /// 整行都能点时，从行的 onTap 调这里。
  void open() => _controller.open();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    // Windows 上的玻璃不模糊背后，选项会和下面的字叠在一起，垫一层底色
    final premium = KanadeGlass.navigationQuality == GlassQuality.premium;
    return GlassMenu(
      controller: _controller,
      settings: premium
          ? null
          : KanadeGlass.surfaceSettings(context).copyWith(
              glassColor: scheme.surfaceContainerHigh.withValues(alpha: 0.85),
              // 设置页用 liveBackdrop，Windows 上菜单直接模糊背后；10 和原来共享纹理的模糊一样
              blur: Platform.isWindows ? 10 : null,
            ),
      trigger: widget.child,
      menuSemanticLabel: widget.title,
      menuWidth: 220,
      autoAdjustToScreen: true,
      useRootOverlay: true,
      quality: KanadeGlass.navigationQuality,
      morphSpeed: MorphSpeed.slow,
      // 最多露出 7 行半（上下内边距 12，行高 44、行距 2），多的滑动，半行提示还能往下滑。
      maxStackHeight:
          24 + 7.5 * (MediaQuery.textScalerOf(context).scale(44) + 2),
      items: [
        for (final v in widget.values)
          GlassMenuItem(
            title: widget.label(v),
            trailing: v == widget.selected
                ? Icon(Icons.check_rounded, size: 18, color: primary)
                : null,
            semanticsChecked: v == widget.selected,
            onTap: () {
              if (v != widget.selected) widget.onSelected(v);
            },
          ),
      ],
    );
  }
}

/// 下拉选项平时的样子：灰色的当前值加箭头。
class _Value extends StatelessWidget {
  const _Value(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: TextStyle(fontSize: 14, color: muted)),
        Icon(Icons.chevron_right, size: 20, color: muted),
      ],
    );
  }
}

/// 一组设置：灰色小标题（宽屏是大一点的黑字）+ 一张圆角卡片。
class _Group extends StatelessWidget {
  const _Group(this.frame, {required this.rows, this.after});

  final _Frame frame;
  final List<Widget> rows;

  /// 卡片下面单独的一块（退出登录）。
  final Widget? after;

  @override
  Widget build(BuildContext context) {
    final (:title, :wide, :first) = frame;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(top: first ? (wide ? 0 : 4) : (wide ? 28 : 18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4, 0, 4, wide ? 10 : 8),
            child: Text(
              title,
              style: wide
                  ? TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    )
                  : TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
            ),
          ),
          _Card(children: rows),
          if (after case final after?) ...[const SizedBox(height: 18), after],
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// 每行左边的图标小方块。
class _Tile extends StatelessWidget {
  const _Tile(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 19, color: scheme.onSurfaceVariant),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.title, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          // Windows 上中文 w500 会一个字粗一个字细，用 w600
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              hint,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// 一行设置：图标、标题和说明，右边是当前值（下拉菜单）、箭头，或者自己的按钮。
class _Item extends StatelessWidget {
  const _Item({
    required this.icon,
    required this.title,
    this.hint,
    this.value,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? hint;

  /// 自己带箭头；有它或 [trailing] 时不再加箭头。
  final Widget? value;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final value = this.value;
    final trailing = this.trailing;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              _Tile(icon),
              const SizedBox(width: 14),
              Expanded(
                child: _Label(title: title, hint: hint),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                value,
              ] else if (onTap != null && trailing == null)
                Icon(Icons.chevron_right, size: 20, color: muted),
              if (trailing != null) ...[const SizedBox(width: 12), trailing],
            ],
          ),
        ),
      ),
    );
  }
}

/// 选项少的设置：标题下面一排直接点选。
class _SegmentedItem extends StatelessWidget {
  const _SegmentedItem({
    required this.icon,
    required this.title,
    this.hint,
    required this.segments,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final List<_Segment> segments;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Tile(icon),
              const SizedBox(width: 14),
              Expanded(
                child: _Label(title: title, hint: hint),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: segments),
            ),
          ),
        ],
      ),
    );
  }
}

/// 标题右边是当前值，下面一条滑块。
class _SliderItem extends StatelessWidget {
  const _SliderItem({
    required this.icon,
    required this.title,
    required this.value,
    required this.slider,
  });

  final IconData icon;
  final String title;
  final String value;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Tile(icon),
              const SizedBox(width: 14),
              Expanded(child: _Label(title: title)),
              Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(left: 40), child: slider),
        ],
      ),
    );
  }
}

/// 选中是白底黑字（浅色是黑底白字）。
class _Segment extends StatelessWidget {
  const _Segment({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.onSecondaryContainer
        : scheme.onSurfaceVariant;
    return Expanded(
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: selected ? null : onTap,
          child: SizedBox(
            height: 32,
            child: Center(
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
                maxLines: 1,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: scheme.surfaceContainerHigh,
        foregroundColor: scheme.onSurface,
        disabledBackgroundColor: scheme.surfaceContainerHigh,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      child: Text(AppLocalizations.of(context).clear),
    );
  }
}

/// 宽屏左边的分类，点了滚到那一类。和桌面侧栏一样不要按下的水波纹。
/// 选中的底色不在这里画，由外面那块滑动的底色负责；这里只让字和图标的颜色跟着渐变。
class _CategoryTab extends StatelessWidget {
  const _CategoryTab({
    required this.icon,
    required this.title,
    required this.selected,
    required this.onTap,
  });

  static const height = 40.0;
  static const _gap = 2.0;

  /// 每一项占的高度，滑动底色按它算位置。
  static const extent = height + _gap;

  final IconData icon;
  final String title;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: _gap),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          // 悬停色不能跟着选中变：鼠标还在上面时 InkWell 不会换掉已经画上的悬停色，
          // 点了以后会把旧的深色盖在白色选中块上，直到鼠标移开。
          // 用前景色的淡叠加，在选中块上自然看不出来。
          hoverColor: scheme.onSurface.withValues(alpha: 0.06),
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              // 换深浅色时直接变，不渐变：圆形切换动画里看得到新画面，渐变会露出一瞬间看不清的字
              child: TweenAnimationBuilder<Color?>(
                key: ValueKey(theme.brightness),
                tween: ColorTween(
                  end: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurfaceVariant,
                ),
                duration: const Duration(milliseconds: 200),
                builder: (context, color, _) => Row(
                  children: [
                    Icon(icon, size: 19, color: color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
