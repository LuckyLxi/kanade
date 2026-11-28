import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n_ext.dart';
import '../player/player_controller.dart';
import 'widgets.dart';

class EqualizerPage extends StatelessWidget {
  const EqualizerPage({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const EqualizerPage());

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final player = context.read<PlayerController>();
    final enabled = context.select<PlayerController, bool>((p) => p.eqEnabled);
    final bands = context.select<PlayerController, List<double>>(
      (p) => p.eqBands,
    );
    final flat = bands.every((b) => b == 0);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.equalizer),
        actions: [
          TextButton(
            onPressed: flat
                ? null
                : () => player.setEqBands(List.filled(bands.length, 0)),
            child: Text(l.equalizerReset),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Material(
                color: scheme.surfaceContainer,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => player.setEqEnabled(!enabled),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l.equalizerEnable,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    l.equalizerEnableHint,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      height: 1.4,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Switch(
                              value: enabled,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged: player.setEqEnabled,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 14),
                      child: Row(
                        children: [
                          for (var i = 0; i < bands.length; i++)
                            Expanded(
                              child: _Band(
                                frequency: PlayerController.eqFrequencies[i],
                                gain: bands[i],
                                onChanged: enabled
                                    ? (v) => player.setEqBands(
                                        List.of(bands)..[i] = v,
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const BottomSpacer(),
        ],
      ),
    );
  }
}

String _gainText(double db) {
  if (db == 0) return '0';
  final text = db == db.roundToDouble()
      ? db.round().abs().toString()
      : db.abs().toStringAsFixed(1);
  return '${db > 0 ? '+' : '-'}$text';
}

String _frequencyText(int hz) => hz >= 1000 ? '${hz ~/ 1000}k' : '$hz';

/// 一段：上面是增益，中间竖着的滑条，下面是频率。
class _Band extends StatelessWidget {
  const _Band({
    required this.frequency,
    required this.gain,
    required this.onChanged,
  });

  final int frequency;
  final double gain;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = TextStyle(
      fontSize: 11.5,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final track = scheme.surfaceContainerHighest;
    return Column(
      children: [
        Text(_gainText(gain), style: label),
        const SizedBox(height: 6),
        SizedBox(
          height: 220,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 每段中间的一小截连成一条 0 dB 线
              Container(height: 1, color: scheme.outlineVariant),
              RotatedBox(
                quarterTurns: 3,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    // 两边同色：增益从 0 往上下走，从底部填色反而误导
                    activeTrackColor: track,
                    inactiveTrackColor: track,
                    disabledActiveTrackColor: track,
                    disabledInactiveTrackColor: track,
                    thumbColor: scheme.primary,
                    overlayShape: SliderComponentShape.noOverlay,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 9,
                      disabledThumbRadius: 7,
                    ),
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                  ),
                  child: Slider(
                    value: gain,
                    min: -PlayerController.eqMaxDb,
                    max: PlayerController.eqMaxDb,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    semanticFormatterCallback: (v) =>
                        '${_frequencyText(frequency)} Hz ${_gainText(v)} dB',
                    // 不设 divisions：分档的 Slider 每次换值都要缓动 75 ms，拖起来不跟手
                    onChanged: onChanged == null
                        ? null
                        : (v) {
                            final snapped = (v * 2).round() / 2;
                            if (snapped != gain) onChanged!(snapped);
                          },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(_frequencyText(frequency), style: label),
      ],
    );
  }
}
