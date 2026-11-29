import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../src/rust/api/music.dart' as api;

/// 歌词显示：逐字点亮、罗马音、翻译，以及播放页歌词的字号、粗细、对齐和动效。
/// 歌曲没有对应的数据时开着也不显示。
class LyricSettings extends ChangeNotifier {
  LyricSettings()
    : wordByWord = api.getPref(key: _wordByWordKey) != 'false',
      romaji = api.getPref(key: _romajiKey) != 'false',
      translation = api.getPref(key: _translationKey) != 'false',
      keepScreenOn =
          Platform.isAndroid && api.getPref(key: _keepScreenOnKey) == 'true',
      fontSize =
          (int.tryParse(api.getPref(key: _fontSizeKey) ?? '') ??
                  defaultFontSize)
              .clamp(minFontSize, maxFontSize),
      fontWeight = (int.tryParse(api.getPref(key: _fontWeightKey) ?? '') ?? 800)
          .clamp(minFontWeight, maxFontWeight),
      centered = api.getPref(key: _centeredKey) == 'true',
      blur = api.getPref(key: _blurKey) != 'false',
      stagger = api.getPref(key: _staggerKey) != 'false';

  static const _wordByWordKey = 'lyric_word_by_word';
  static const _romajiKey = 'lyric_romaji';
  static const _translationKey = 'lyric_translation';
  static const _keepScreenOnKey = 'lyric_keep_screen_on';
  static const _fontSizeKey = 'lyric_font_size';
  static const _fontWeightKey = 'lyric_font_weight';
  static const _centeredKey = 'lyric_centered';
  static const _blurKey = 'lyric_blur';
  static const _staggerKey = 'lyric_stagger';

  static const defaultFontSize = 28;
  static const minFontSize = 20;
  static const maxFontSize = 40;
  static const minFontWeight = 300;
  static const maxFontWeight = 900;

  bool wordByWord;
  bool romaji;
  bool translation;

  /// 停在歌词页时屏幕不自动熄灭。只在 Android 上有。
  bool keepScreenOn;

  /// 窄屏播放页的歌词字号，1 号一档。宽屏默认字号更大，按同样的比例放大。
  int fontSize;

  /// [minFontWeight]~[maxFontWeight] 的字重，100 一档。
  int fontWeight;
  bool centered;

  /// 离当前行越远越模糊。
  bool blur;

  /// 换句时一行接一行像波浪一样错开出发；关掉时所有行一起动。
  bool stagger;

  FontWeight get weight => FontWeight.values[fontWeight ~/ 100 - 1];

  void setWordByWord(bool v) {
    wordByWord = v;
    api.setPref(key: _wordByWordKey, value: '$v');
    notifyListeners();
  }

  void setRomaji(bool v) {
    romaji = v;
    api.setPref(key: _romajiKey, value: '$v');
    notifyListeners();
  }

  void setTranslation(bool v) {
    translation = v;
    api.setPref(key: _translationKey, value: '$v');
    notifyListeners();
  }

  void setKeepScreenOn(bool v) {
    keepScreenOn = v;
    api.setPref(key: _keepScreenOnKey, value: '$v');
    notifyListeners();
  }

  void setFontSize(int v) {
    if (v == fontSize) return;
    fontSize = v;
    api.setPref(key: _fontSizeKey, value: '$v');
    notifyListeners();
  }

  void setFontWeight(int v) {
    if (v == fontWeight) return;
    fontWeight = v;
    api.setPref(key: _fontWeightKey, value: '$v');
    notifyListeners();
  }

  void setCentered(bool v) {
    centered = v;
    api.setPref(key: _centeredKey, value: '$v');
    notifyListeners();
  }

  void setBlur(bool v) {
    blur = v;
    api.setPref(key: _blurKey, value: '$v');
    notifyListeners();
  }

  void setStagger(bool v) {
    stagger = v;
    api.setPref(key: _staggerKey, value: '$v');
    notifyListeners();
  }
}
