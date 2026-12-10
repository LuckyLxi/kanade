// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In zh, this message translates to:
  /// **'Kanade'**
  String get appTitle;

  /// No description provided for @tabDiscover.
  ///
  /// In zh, this message translates to:
  /// **'发现'**
  String get tabDiscover;

  /// No description provided for @tabSearch.
  ///
  /// In zh, this message translates to:
  /// **'搜索'**
  String get tabSearch;

  /// No description provided for @tabMine.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get tabMine;

  /// No description provided for @pressBackAgainToExit.
  ///
  /// In zh, this message translates to:
  /// **'再按一次退出'**
  String get pressBackAgainToExit;

  /// No description provided for @windowMinimize.
  ///
  /// In zh, this message translates to:
  /// **'最小化'**
  String get windowMinimize;

  /// No description provided for @windowMaximize.
  ///
  /// In zh, this message translates to:
  /// **'最大化'**
  String get windowMaximize;

  /// No description provided for @windowRestore.
  ///
  /// In zh, this message translates to:
  /// **'向下还原'**
  String get windowRestore;

  /// No description provided for @windowClose.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get windowClose;

  /// No description provided for @language.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get languageSystem;

  /// No description provided for @themeToDark.
  ///
  /// In zh, this message translates to:
  /// **'切换到深色'**
  String get themeToDark;

  /// No description provided for @themeToLight.
  ///
  /// In zh, this message translates to:
  /// **'切换到浅色'**
  String get themeToLight;

  /// No description provided for @retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get retry;

  /// No description provided for @retrying.
  ///
  /// In zh, this message translates to:
  /// **'正在重试…'**
  String get retrying;

  /// No description provided for @loading.
  ///
  /// In zh, this message translates to:
  /// **'加载中'**
  String get loading;

  /// No description provided for @cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get cancel;

  /// No description provided for @loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载失败：{error}'**
  String loadFailed(String error);

  /// No description provided for @recommendedPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'推荐歌单'**
  String get recommendedPlaylists;

  /// No description provided for @recommendedSongs.
  ///
  /// In zh, this message translates to:
  /// **'为你推荐'**
  String get recommendedSongs;

  /// No description provided for @discoverRecommend.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get discoverRecommend;

  /// No description provided for @discoverToplists.
  ///
  /// In zh, this message translates to:
  /// **'排行榜'**
  String get discoverToplists;

  /// No description provided for @radioGuessYouLike.
  ///
  /// In zh, this message translates to:
  /// **'猜你喜欢'**
  String get radioGuessYouLike;

  /// No description provided for @radioRadar.
  ///
  /// In zh, this message translates to:
  /// **'刷歌模式'**
  String get radioRadar;

  /// No description provided for @radioGuessYouLikeHint.
  ///
  /// In zh, this message translates to:
  /// **'按你的口味一直放'**
  String get radioGuessYouLikeHint;

  /// No description provided for @radioRadarHint.
  ///
  /// In zh, this message translates to:
  /// **'一首接一首'**
  String get radioRadarHint;

  /// No description provided for @radioFailed.
  ///
  /// In zh, this message translates to:
  /// **'电台没取到歌：{error}'**
  String radioFailed(String error);

  /// No description provided for @feedColumnTitle.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」的专属乐流'**
  String feedColumnTitle(String name);

  /// No description provided for @viewAllSongs.
  ///
  /// In zh, this message translates to:
  /// **'查看全部 {count} 首'**
  String viewAllSongs(int count);

  /// 榜单期数
  ///
  /// In zh, this message translates to:
  /// **'更新于 {period}'**
  String updatedAt(String period);

  /// No description provided for @playAll.
  ///
  /// In zh, this message translates to:
  /// **'播放全部 ({count})'**
  String playAll(int count);

  /// No description provided for @playAllTitle.
  ///
  /// In zh, this message translates to:
  /// **'播放全部'**
  String get playAllTitle;

  /// No description provided for @recentSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'在最近播放中搜索'**
  String get recentSearchHint;

  /// No description provided for @recentNewestFirst.
  ///
  /// In zh, this message translates to:
  /// **'从新到旧'**
  String get recentNewestFirst;

  /// No description provided for @songCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 首'**
  String songCount(int count);

  /// No description provided for @searchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索歌曲、歌手、专辑、视频'**
  String get searchHint;

  /// No description provided for @recognizeSong.
  ///
  /// In zh, this message translates to:
  /// **'听歌识曲'**
  String get recognizeSong;

  /// No description provided for @recognizeListening.
  ///
  /// In zh, this message translates to:
  /// **'正在听…'**
  String get recognizeListening;

  /// No description provided for @recognizeHint.
  ///
  /// In zh, this message translates to:
  /// **'让麦克风靠近正在播放的音乐'**
  String get recognizeHint;

  /// No description provided for @recognizeElapsed.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒'**
  String recognizeElapsed(int seconds);

  /// No description provided for @recognizeNotFound.
  ///
  /// In zh, this message translates to:
  /// **'没听出来是哪首歌'**
  String get recognizeNotFound;

  /// No description provided for @recognizeAgain.
  ///
  /// In zh, this message translates to:
  /// **'再识别一次'**
  String get recognizeAgain;

  /// No description provided for @recognizeNoMic.
  ///
  /// In zh, this message translates to:
  /// **'没有麦克风权限'**
  String get recognizeNoMic;

  /// No description provided for @recognizeBubble.
  ///
  /// In zh, this message translates to:
  /// **'开启悬浮按钮'**
  String get recognizeBubble;

  /// No description provided for @recognizeBubbleHint.
  ///
  /// In zh, this message translates to:
  /// **'切到别的软件也能接着识曲'**
  String get recognizeBubbleHint;

  /// No description provided for @recognizeSourceMic.
  ///
  /// In zh, this message translates to:
  /// **'麦克风'**
  String get recognizeSourceMic;

  /// No description provided for @recognizeSourcePhone.
  ///
  /// In zh, this message translates to:
  /// **'手机内声音'**
  String get recognizeSourcePhone;

  /// No description provided for @recognizeSourceComputer.
  ///
  /// In zh, this message translates to:
  /// **'电脑内声音'**
  String get recognizeSourceComputer;

  /// No description provided for @recognizeHintPhone.
  ///
  /// In zh, this message translates to:
  /// **'识别这台手机正在播放的声音'**
  String get recognizeHintPhone;

  /// No description provided for @recognizeHintComputer.
  ///
  /// In zh, this message translates to:
  /// **'识别这台电脑正在播放的声音'**
  String get recognizeHintComputer;

  /// No description provided for @recognizeCaptureDenied.
  ///
  /// In zh, this message translates to:
  /// **'需要授权才能录手机内声音，已改用麦克风'**
  String get recognizeCaptureDenied;

  /// No description provided for @recognizeSilent.
  ///
  /// In zh, this message translates to:
  /// **'没录到声音，可能没在播放，或者该应用不允许录制'**
  String get recognizeSilent;

  /// No description provided for @recognizePaused.
  ///
  /// In zh, this message translates to:
  /// **'已暂停'**
  String get recognizePaused;

  /// No description provided for @recognizeTapResume.
  ///
  /// In zh, this message translates to:
  /// **'点图标重新开始听'**
  String get recognizeTapResume;

  /// No description provided for @searchPrompt.
  ///
  /// In zh, this message translates to:
  /// **'输入关键词后回车搜索'**
  String get searchPrompt;

  /// No description provided for @searchKindAll.
  ///
  /// In zh, this message translates to:
  /// **'综合'**
  String get searchKindAll;

  /// No description provided for @searchMoreSongs.
  ///
  /// In zh, this message translates to:
  /// **'更多单曲'**
  String get searchMoreSongs;

  /// No description provided for @searchRelated.
  ///
  /// In zh, this message translates to:
  /// **'相关搜索'**
  String get searchRelated;

  /// No description provided for @searchRecommended.
  ///
  /// In zh, this message translates to:
  /// **'猜你想搜'**
  String get searchRecommended;

  /// No description provided for @filterSongsHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索歌名、歌手'**
  String get filterSongsHint;

  /// No description provided for @locateCurrentSong.
  ///
  /// In zh, this message translates to:
  /// **'定位到正在播放'**
  String get locateCurrentSong;

  /// No description provided for @searchNoResults.
  ///
  /// In zh, this message translates to:
  /// **'没有找到相关结果'**
  String get searchNoResults;

  /// No description provided for @searchFailed.
  ///
  /// In zh, this message translates to:
  /// **'搜索失败：{error}'**
  String searchFailed(String error);

  /// No description provided for @searchTotal.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 首'**
  String searchTotal(int count);

  /// No description provided for @quality.
  ///
  /// In zh, this message translates to:
  /// **'音质'**
  String get quality;

  /// No description provided for @qualityLoading.
  ///
  /// In zh, this message translates to:
  /// **'正在获取音质'**
  String get qualityLoading;

  /// No description provided for @qualityFailed.
  ///
  /// In zh, this message translates to:
  /// **'音质获取失败：{error}'**
  String qualityFailed(String error);

  /// No description provided for @qualityFailedRetry.
  ///
  /// In zh, this message translates to:
  /// **'音质获取失败，点击重试'**
  String get qualityFailedRetry;

  /// No description provided for @qualityNoneForSong.
  ///
  /// In zh, this message translates to:
  /// **'歌曲暂无可用音质'**
  String get qualityNoneForSong;

  /// No description provided for @qualityNone.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用音质'**
  String get qualityNone;

  /// No description provided for @qualityWithReason.
  ///
  /// In zh, this message translates to:
  /// **'{quality}（{reason}）'**
  String qualityWithReason(String quality, String reason);

  /// No description provided for @qualityLow.
  ///
  /// In zh, this message translates to:
  /// **'流畅 96k'**
  String get qualityLow;

  /// No description provided for @qualityStandard.
  ///
  /// In zh, this message translates to:
  /// **'标准 128k'**
  String get qualityStandard;

  /// No description provided for @qualityHigh.
  ///
  /// In zh, this message translates to:
  /// **'高品质 320k'**
  String get qualityHigh;

  /// No description provided for @qualityLossless.
  ///
  /// In zh, this message translates to:
  /// **'无损 FLAC'**
  String get qualityLossless;

  /// No description provided for @qualityMaster.
  ///
  /// In zh, this message translates to:
  /// **'臻品母带'**
  String get qualityMaster;

  /// No description provided for @qualityAtmos.
  ///
  /// In zh, this message translates to:
  /// **'臻品音质'**
  String get qualityAtmos;

  /// No description provided for @qualityAtmos51.
  ///
  /// In zh, this message translates to:
  /// **'臻品全景声 5.1'**
  String get qualityAtmos51;

  /// No description provided for @qualityAtmos71.
  ///
  /// In zh, this message translates to:
  /// **'臻品全景声 7.1'**
  String get qualityAtmos71;

  /// No description provided for @qualityDolby.
  ///
  /// In zh, this message translates to:
  /// **'杜比全景声'**
  String get qualityDolby;

  /// No description provided for @qualityOgg320.
  ///
  /// In zh, this message translates to:
  /// **'高品质 OGG 320k'**
  String get qualityOgg320;

  /// No description provided for @qualityAiCodec.
  ///
  /// In zh, this message translates to:
  /// **'AI 音质'**
  String get qualityAiCodec;

  /// No description provided for @reasonUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'播放器暂不支持此格式'**
  String get reasonUnsupported;

  /// No description provided for @reasonUnverified.
  ///
  /// In zh, this message translates to:
  /// **'暂未通过播放验证'**
  String get reasonUnverified;

  /// No description provided for @reasonNoPermission.
  ///
  /// In zh, this message translates to:
  /// **'当前账号无权限'**
  String get reasonNoPermission;

  /// No description provided for @reasonDeviceRestricted.
  ///
  /// In zh, this message translates to:
  /// **'播放设备受限'**
  String get reasonDeviceRestricted;

  /// No description provided for @reasonNoLink.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用链接'**
  String get reasonNoLink;

  /// No description provided for @reasonVerifyFailed.
  ///
  /// In zh, this message translates to:
  /// **'音质验证失败，请稍后重试'**
  String get reasonVerifyFailed;

  /// No description provided for @reasonFileUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'音频文件暂不可用'**
  String get reasonFileUnavailable;

  /// No description provided for @logout.
  ///
  /// In zh, this message translates to:
  /// **'退出登录'**
  String get logout;

  /// No description provided for @myProfile.
  ///
  /// In zh, this message translates to:
  /// **'个人主页'**
  String get myProfile;

  /// No description provided for @notLoggedIn.
  ///
  /// In zh, this message translates to:
  /// **'未登录'**
  String get notLoggedIn;

  /// No description provided for @loginMethods.
  ///
  /// In zh, this message translates to:
  /// **'选择登录方式'**
  String get loginMethods;

  /// No description provided for @loginQqHint.
  ///
  /// In zh, this message translates to:
  /// **'用手机 QQ 扫一扫'**
  String get loginQqHint;

  /// No description provided for @loginWechatHint.
  ///
  /// In zh, this message translates to:
  /// **'用微信扫一扫'**
  String get loginWechatHint;

  /// No description provided for @loginQqMusicHint.
  ///
  /// In zh, this message translates to:
  /// **'在 QQ 音乐 App 里确认'**
  String get loginQqMusicHint;

  /// No description provided for @loginPrompt.
  ///
  /// In zh, this message translates to:
  /// **'登录后可以同步你的歌单，并播放账号有权限的歌曲'**
  String get loginPrompt;

  /// No description provided for @loginQq.
  ///
  /// In zh, this message translates to:
  /// **'QQ 扫码登录'**
  String get loginQq;

  /// No description provided for @loginWechat.
  ///
  /// In zh, this message translates to:
  /// **'微信扫码登录'**
  String get loginWechat;

  /// No description provided for @loginQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'QQ 音乐授权登录'**
  String get loginQqMusic;

  /// No description provided for @loginCookie.
  ///
  /// In zh, this message translates to:
  /// **'使用 Cookie 登录'**
  String get loginCookie;

  /// No description provided for @noPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'还没有歌单'**
  String get noPlaylists;

  /// No description provided for @qrLoading.
  ///
  /// In zh, this message translates to:
  /// **'正在获取二维码…'**
  String get qrLoading;

  /// No description provided for @qrScanHintQq.
  ///
  /// In zh, this message translates to:
  /// **'请使用手机 QQ 扫码'**
  String get qrScanHintQq;

  /// No description provided for @qrScanHintWechat.
  ///
  /// In zh, this message translates to:
  /// **'请使用手机微信扫码'**
  String get qrScanHintWechat;

  /// No description provided for @qrScanHintQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'请使用 QQ 音乐 App 扫码，将登录 App 当前的账号'**
  String get qrScanHintQqMusic;

  /// No description provided for @qrScanned.
  ///
  /// In zh, this message translates to:
  /// **'已扫码，请在手机上确认'**
  String get qrScanned;

  /// No description provided for @qrExpired.
  ///
  /// In zh, this message translates to:
  /// **'二维码已过期'**
  String get qrExpired;

  /// No description provided for @qrRefused.
  ///
  /// In zh, this message translates to:
  /// **'已在手机上取消登录'**
  String get qrRefused;

  /// No description provided for @qrRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新二维码'**
  String get qrRefresh;

  /// No description provided for @qrOpenQq.
  ///
  /// In zh, this message translates to:
  /// **'跳转 QQ 登录'**
  String get qrOpenQq;

  /// No description provided for @qrQqNotInstalled.
  ///
  /// In zh, this message translates to:
  /// **'无法打开 QQ，请确认已安装手机 QQ'**
  String get qrQqNotInstalled;

  /// No description provided for @qrSaveImage.
  ///
  /// In zh, this message translates to:
  /// **'保存二维码'**
  String get qrSaveImage;

  /// No description provided for @qrSavedQq.
  ///
  /// In zh, this message translates to:
  /// **'已保存到相册，在 QQ「扫一扫」右上角选择相册图片即可'**
  String get qrSavedQq;

  /// No description provided for @qrOpenQqMusic.
  ///
  /// In zh, this message translates to:
  /// **'跳转 QQ 音乐授权'**
  String get qrOpenQqMusic;

  /// No description provided for @qrQqMusicNotInstalled.
  ///
  /// In zh, this message translates to:
  /// **'无法打开 QQ 音乐，请确认已安装 QQ 音乐 App'**
  String get qrQqMusicNotInstalled;

  /// No description provided for @qrWechatSameDeviceTip.
  ///
  /// In zh, this message translates to:
  /// **'微信不支持本机登录。如果 QQ 音乐 App 登的是微信号，可以改用「QQ 音乐授权登录」'**
  String get qrWechatSameDeviceTip;

  /// No description provided for @qrSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String qrSaveFailed(String error);

  /// No description provided for @qrFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取二维码失败：{error}'**
  String qrFailed(String error);

  /// No description provided for @cookieLoginTitle.
  ///
  /// In zh, this message translates to:
  /// **'Cookie 登录'**
  String get cookieLoginTitle;

  /// No description provided for @cookieLoginHint.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器登录 y.qq.com 后，从开发者工具复制 Cookie 粘贴到这里（需要包含 uin 和 qm_keyst）。'**
  String get cookieLoginHint;

  /// No description provided for @login.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get login;

  /// No description provided for @swipeForLyrics.
  ///
  /// In zh, this message translates to:
  /// **'← 左滑查看歌词'**
  String get swipeForLyrics;

  /// No description provided for @noLyrics.
  ///
  /// In zh, this message translates to:
  /// **'暂无歌词'**
  String get noLyrics;

  /// No description provided for @lyricOptions.
  ///
  /// In zh, this message translates to:
  /// **'歌词设置'**
  String get lyricOptions;

  /// No description provided for @lyricWordByWord.
  ///
  /// In zh, this message translates to:
  /// **'逐字歌词'**
  String get lyricWordByWord;

  /// No description provided for @lyricWordByWordHint.
  ///
  /// In zh, this message translates to:
  /// **'跟着演唱一个字一个字点亮'**
  String get lyricWordByWordHint;

  /// No description provided for @lyricRomaji.
  ///
  /// In zh, this message translates to:
  /// **'罗马音'**
  String get lyricRomaji;

  /// No description provided for @lyricRomajiHint.
  ///
  /// In zh, this message translates to:
  /// **'日语、韩语歌在歌词下面显示读音'**
  String get lyricRomajiHint;

  /// No description provided for @lyricTranslation.
  ///
  /// In zh, this message translates to:
  /// **'歌词翻译'**
  String get lyricTranslation;

  /// No description provided for @lyricTranslationHint.
  ///
  /// In zh, this message translates to:
  /// **'外语歌在歌词下面显示中文翻译'**
  String get lyricTranslationHint;

  /// No description provided for @lyricKeepScreenOn.
  ///
  /// In zh, this message translates to:
  /// **'歌词页屏幕常亮'**
  String get lyricKeepScreenOn;

  /// No description provided for @lyricKeepScreenOnHint.
  ///
  /// In zh, this message translates to:
  /// **'停在歌词页时屏幕不会自动熄灭'**
  String get lyricKeepScreenOnHint;

  /// No description provided for @lyricFontSize.
  ///
  /// In zh, this message translates to:
  /// **'字号'**
  String get lyricFontSize;

  /// No description provided for @lyricFontWeight.
  ///
  /// In zh, this message translates to:
  /// **'粗细'**
  String get lyricFontWeight;

  /// No description provided for @lyricAlign.
  ///
  /// In zh, this message translates to:
  /// **'对齐'**
  String get lyricAlign;

  /// No description provided for @lyricBlur.
  ///
  /// In zh, this message translates to:
  /// **'歌词模糊'**
  String get lyricBlur;

  /// No description provided for @lyricBlurHint.
  ///
  /// In zh, this message translates to:
  /// **'离当前句越远越模糊'**
  String get lyricBlurHint;

  /// No description provided for @lyricStagger.
  ///
  /// In zh, this message translates to:
  /// **'交错动画'**
  String get lyricStagger;

  /// No description provided for @lyricStaggerHint.
  ///
  /// In zh, this message translates to:
  /// **'换句时歌词一行接一行依次滑动'**
  String get lyricStaggerHint;

  /// No description provided for @softwareRendering.
  ///
  /// In zh, this message translates to:
  /// **'禁用硬件加速'**
  String get softwareRendering;

  /// No description provided for @softwareRenderingHint.
  ///
  /// In zh, this message translates to:
  /// **'不用显卡绘制界面，可能会变卡，重启 Kanade 后生效'**
  String get softwareRenderingHint;

  /// No description provided for @modeSequence.
  ///
  /// In zh, this message translates to:
  /// **'列表循环'**
  String get modeSequence;

  /// No description provided for @modeRepeatOne.
  ///
  /// In zh, this message translates to:
  /// **'单曲循环'**
  String get modeRepeatOne;

  /// No description provided for @modeShuffle.
  ///
  /// In zh, this message translates to:
  /// **'随机播放'**
  String get modeShuffle;

  /// No description provided for @lyrics.
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get lyrics;

  /// No description provided for @upNext.
  ///
  /// In zh, this message translates to:
  /// **'接下来播放'**
  String get upNext;

  /// No description provided for @playNext.
  ///
  /// In zh, this message translates to:
  /// **'下一首播放'**
  String get playNext;

  /// No description provided for @queuedNext.
  ///
  /// In zh, this message translates to:
  /// **'已添加到下一首播放'**
  String get queuedNext;

  /// No description provided for @alreadyPlaying.
  ///
  /// In zh, this message translates to:
  /// **'正在播放这首歌'**
  String get alreadyPlaying;

  /// No description provided for @volume.
  ///
  /// In zh, this message translates to:
  /// **'音量'**
  String get volume;

  /// No description provided for @mute.
  ///
  /// In zh, this message translates to:
  /// **'静音'**
  String get mute;

  /// No description provided for @unmute.
  ///
  /// In zh, this message translates to:
  /// **'取消静音'**
  String get unmute;

  /// No description provided for @queue.
  ///
  /// In zh, this message translates to:
  /// **'播放队列'**
  String get queue;

  /// No description provided for @removeFromQueue.
  ///
  /// In zh, this message translates to:
  /// **'从队列移除'**
  String get removeFromQueue;

  /// No description provided for @reorderQueue.
  ///
  /// In zh, this message translates to:
  /// **'拖动调整顺序'**
  String get reorderQueue;

  /// No description provided for @playbackError.
  ///
  /// In zh, this message translates to:
  /// **'播放出错：{error}'**
  String playbackError(String error);

  /// No description provided for @songUnplayable.
  ///
  /// In zh, this message translates to:
  /// **'《{song}》无法播放：{error}'**
  String songUnplayable(String song, String error);

  /// No description provided for @errorNotLoggedIn.
  ///
  /// In zh, this message translates to:
  /// **'尚未登录'**
  String get errorNotLoggedIn;

  /// No description provided for @errorNoPlayableUrl.
  ///
  /// In zh, this message translates to:
  /// **'没有可用的播放链接（可能需要登录或会员）'**
  String get errorNoPlayableUrl;

  /// No description provided for @errorLoginFailed.
  ///
  /// In zh, this message translates to:
  /// **'登录失败：{detail}'**
  String errorLoginFailed(String detail);

  /// No description provided for @errorInvalidCookie.
  ///
  /// In zh, this message translates to:
  /// **'Cookie 里没有 {field}'**
  String errorInvalidCookie(String field);

  /// No description provided for @errorServer.
  ///
  /// In zh, this message translates to:
  /// **'服务器返回错误码 {code}（{api}）'**
  String errorServer(String code, String api);

  /// No description provided for @errorBadResponse.
  ///
  /// In zh, this message translates to:
  /// **'服务器响应异常：{detail}'**
  String errorBadResponse(String detail);

  /// No description provided for @errorNetwork.
  ///
  /// In zh, this message translates to:
  /// **'网络错误：{detail}'**
  String errorNetwork(String detail);

  /// No description provided for @errorInternal.
  ///
  /// In zh, this message translates to:
  /// **'内部错误：{detail}'**
  String errorInternal(String detail);

  /// No description provided for @previousSong.
  ///
  /// In zh, this message translates to:
  /// **'上一首'**
  String get previousSong;

  /// No description provided for @nextSong.
  ///
  /// In zh, this message translates to:
  /// **'下一首'**
  String get nextSong;

  /// No description provided for @play.
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In zh, this message translates to:
  /// **'暂停'**
  String get pause;

  /// No description provided for @like.
  ///
  /// In zh, this message translates to:
  /// **'收藏到我喜欢'**
  String get like;

  /// No description provided for @unlike.
  ///
  /// In zh, this message translates to:
  /// **'取消喜欢'**
  String get unlike;

  /// No description provided for @likeShort.
  ///
  /// In zh, this message translates to:
  /// **'喜欢'**
  String get likeShort;

  /// No description provided for @likedShort.
  ///
  /// In zh, this message translates to:
  /// **'已喜欢'**
  String get likedShort;

  /// No description provided for @liked.
  ///
  /// In zh, this message translates to:
  /// **'已添加到我喜欢'**
  String get liked;

  /// No description provided for @unliked.
  ///
  /// In zh, this message translates to:
  /// **'已取消喜欢'**
  String get unliked;

  /// No description provided for @addToPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'加入歌单'**
  String get addToPlaylist;

  /// No description provided for @addedToPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'已加入「{name}」'**
  String addedToPlaylist(String name);

  /// No description provided for @removeFromPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'从歌单中删除'**
  String get removeFromPlaylist;

  /// No description provided for @removedFromPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'已从「{name}」删除'**
  String removedFromPlaylist(String name);

  /// No description provided for @actionFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败：{error}'**
  String actionFailed(String error);

  /// No description provided for @loginRequired.
  ///
  /// In zh, this message translates to:
  /// **'请先在「我的」页登录'**
  String get loginRequired;

  /// No description provided for @noMyPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'没有可加入的歌单'**
  String get noMyPlaylists;

  /// No description provided for @more.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get more;

  /// No description provided for @singerLabel.
  ///
  /// In zh, this message translates to:
  /// **'歌手'**
  String get singerLabel;

  /// No description provided for @albumLabel.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get albumLabel;

  /// No description provided for @comments.
  ///
  /// In zh, this message translates to:
  /// **'评论'**
  String get comments;

  /// No description provided for @commentsRecommended.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get commentsRecommended;

  /// No description provided for @noComments.
  ///
  /// In zh, this message translates to:
  /// **'还没有评论'**
  String get noComments;

  /// No description provided for @commentCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条评论'**
  String commentCount(String count);

  /// No description provided for @timeJustNow.
  ///
  /// In zh, this message translates to:
  /// **'刚刚'**
  String get timeJustNow;

  /// No description provided for @timeMinutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 分钟前'**
  String timeMinutesAgo(int count);

  /// No description provided for @timeHoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 小时前'**
  String timeHoursAgo(int count);

  /// No description provided for @timeDaysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 天前'**
  String timeDaysAgo(int count);

  /// No description provided for @replies.
  ///
  /// In zh, this message translates to:
  /// **'回复'**
  String get replies;

  /// No description provided for @replyCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条回复'**
  String replyCount(int count);

  /// No description provided for @replyTo.
  ///
  /// In zh, this message translates to:
  /// **'回复 {name}：'**
  String replyTo(String name);

  /// No description provided for @loadMore.
  ///
  /// In zh, this message translates to:
  /// **'加载更多'**
  String get loadMore;

  /// No description provided for @tabSongs.
  ///
  /// In zh, this message translates to:
  /// **'歌曲'**
  String get tabSongs;

  /// No description provided for @tabAlbums.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get tabAlbums;

  /// No description provided for @publishedOn.
  ///
  /// In zh, this message translates to:
  /// **'发行于 {date}'**
  String publishedOn(String date);

  /// No description provided for @settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settings;

  /// No description provided for @settingsPlayback.
  ///
  /// In zh, this message translates to:
  /// **'播放'**
  String get settingsPlayback;

  /// No description provided for @settingsAppearance.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get settingsAppearance;

  /// No description provided for @settingsStorage.
  ///
  /// In zh, this message translates to:
  /// **'存储'**
  String get settingsStorage;

  /// No description provided for @settingsAccount.
  ///
  /// In zh, this message translates to:
  /// **'账号'**
  String get settingsAccount;

  /// No description provided for @theme.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get theme;

  /// No description provided for @themeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get themeDark;

  /// No description provided for @audioCacheOfLimit.
  ///
  /// In zh, this message translates to:
  /// **'/ 上限 {limit}'**
  String audioCacheOfLimit(Object limit);

  /// No description provided for @audioCacheDisabled.
  ///
  /// In zh, this message translates to:
  /// **'缓存已关闭'**
  String get audioCacheDisabled;

  /// No description provided for @foryouSettings.
  ///
  /// In zh, this message translates to:
  /// **'自定义推荐页'**
  String get foryouSettings;

  /// No description provided for @foryouSettingsHint.
  ///
  /// In zh, this message translates to:
  /// **'首页最上面那排卡片显示哪些，和手机版 QQ 音乐同步'**
  String get foryouSettingsHint;

  /// No description provided for @foryouChoose.
  ///
  /// In zh, this message translates to:
  /// **'可选择显示/隐藏以下内容'**
  String get foryouChoose;

  /// No description provided for @save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get save;

  /// No description provided for @foryouSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get foryouSaved;

  /// No description provided for @foryouSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String foryouSaveFailed(Object error);

  /// No description provided for @defaultQuality.
  ///
  /// In zh, this message translates to:
  /// **'默认音质'**
  String get defaultQuality;

  /// No description provided for @defaultQualityHint.
  ///
  /// In zh, this message translates to:
  /// **'选的音质没有或播不了时会自动降低'**
  String get defaultQualityHint;

  /// No description provided for @songFade.
  ///
  /// In zh, this message translates to:
  /// **'播放过渡'**
  String get songFade;

  /// No description provided for @songFadeHint.
  ///
  /// In zh, this message translates to:
  /// **'切歌、暂停和继续播放时音量渐变'**
  String get songFadeHint;

  /// No description provided for @normalizeVolume.
  ///
  /// In zh, this message translates to:
  /// **'音量均衡'**
  String get normalizeVolume;

  /// No description provided for @normalizeVolumeHint.
  ///
  /// In zh, this message translates to:
  /// **'按 QQ 音乐给的响度把每首歌调到差不多响'**
  String get normalizeVolumeHint;

  /// No description provided for @smartShuffle.
  ///
  /// In zh, this message translates to:
  /// **'智能随机'**
  String get smartShuffle;

  /// No description provided for @smartShuffleHint.
  ///
  /// In zh, this message translates to:
  /// **'随机播放时按你的收听习惯挑歌'**
  String get smartShuffleHint;

  /// No description provided for @recommendInLiked.
  ///
  /// In zh, this message translates to:
  /// **'推荐插播'**
  String get recommendInLiked;

  /// No description provided for @recommendInLikedHint.
  ///
  /// In zh, this message translates to:
  /// **'播放我喜欢时，不时插入一两首你可能喜欢的歌'**
  String get recommendInLikedHint;

  /// No description provided for @recommendedSong.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get recommendedSong;

  /// No description provided for @floatOutput.
  ///
  /// In zh, this message translates to:
  /// **'32 位浮点输出'**
  String get floatOutput;

  /// No description provided for @floatOutputHint.
  ///
  /// In zh, this message translates to:
  /// **'以 32 位浮点格式交给系统，多数歌听不出差别'**
  String get floatOutputHint;

  /// No description provided for @equalizer.
  ///
  /// In zh, this message translates to:
  /// **'均衡器'**
  String get equalizer;

  /// No description provided for @equalizerHint.
  ///
  /// In zh, this message translates to:
  /// **'按频段调高或调低声音'**
  String get equalizerHint;

  /// No description provided for @equalizerOn.
  ///
  /// In zh, this message translates to:
  /// **'开启'**
  String get equalizerOn;

  /// No description provided for @equalizerOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get equalizerOff;

  /// No description provided for @equalizerEnable.
  ///
  /// In zh, this message translates to:
  /// **'启用均衡器'**
  String get equalizerEnable;

  /// No description provided for @equalizerEnableHint.
  ///
  /// In zh, this message translates to:
  /// **'拉得太高时，响的歌可能会破音'**
  String get equalizerEnableHint;

  /// No description provided for @equalizerReset.
  ///
  /// In zh, this message translates to:
  /// **'重置'**
  String get equalizerReset;

  /// No description provided for @songFadeOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get songFadeOff;

  /// No description provided for @songFadeSeconds.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒'**
  String songFadeSeconds(Object seconds);

  /// No description provided for @audioCacheLimit.
  ///
  /// In zh, this message translates to:
  /// **'歌曲缓存上限'**
  String get audioCacheLimit;

  /// No description provided for @audioCacheLimitHint.
  ///
  /// In zh, this message translates to:
  /// **'边听边存，超出后删除最久没听的歌'**
  String get audioCacheLimitHint;

  /// No description provided for @audioCacheOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get audioCacheOff;

  /// No description provided for @audioCacheCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get audioCacheCustom;

  /// No description provided for @audioCacheCustomTitle.
  ///
  /// In zh, this message translates to:
  /// **'自定义缓存上限'**
  String get audioCacheCustomTitle;

  /// No description provided for @audioCacheCustomUnit.
  ///
  /// In zh, this message translates to:
  /// **'MB'**
  String get audioCacheCustomUnit;

  /// No description provided for @audioCacheSize.
  ///
  /// In zh, this message translates to:
  /// **'歌曲缓存'**
  String get audioCacheSize;

  /// No description provided for @apiCacheSize.
  ///
  /// In zh, this message translates to:
  /// **'其他缓存'**
  String get apiCacheSize;

  /// No description provided for @apiCacheSizeHint.
  ///
  /// In zh, this message translates to:
  /// **'歌单、搜索、歌词等数据'**
  String get apiCacheSizeHint;

  /// No description provided for @clear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get clear;

  /// No description provided for @clearAudioCacheConfirm.
  ///
  /// In zh, this message translates to:
  /// **'清除所有已缓存的歌曲？'**
  String get clearAudioCacheConfirm;

  /// No description provided for @clearApiCacheConfirm.
  ///
  /// In zh, this message translates to:
  /// **'清除歌单、搜索、歌词等缓存数据？'**
  String get clearApiCacheConfirm;

  /// No description provided for @cacheCleared.
  ///
  /// In zh, this message translates to:
  /// **'已清除'**
  String get cacheCleared;

  /// No description provided for @logoutConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定退出登录？'**
  String get logoutConfirm;

  /// No description provided for @sessionEndedTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录已失效'**
  String get sessionEndedTitle;

  /// No description provided for @sessionExpired.
  ///
  /// In zh, this message translates to:
  /// **'登录已超过有效期，已自动退出。重新登录后就能继续同步歌单和播放会员歌曲。'**
  String get sessionExpired;

  /// No description provided for @sessionRevoked.
  ///
  /// In zh, this message translates to:
  /// **'登录还没到期就被 QQ 音乐注销了，已自动退出。'**
  String get sessionRevoked;

  /// No description provided for @sessionRejected.
  ///
  /// In zh, this message translates to:
  /// **'QQ 音乐不再接受当前的登录，已自动退出。'**
  String get sessionRejected;

  /// No description provided for @sessionCausesTitle.
  ///
  /// In zh, this message translates to:
  /// **'可能的原因'**
  String get sessionCausesTitle;

  /// No description provided for @sessionCauseOtherDevice.
  ///
  /// In zh, this message translates to:
  /// **'账号在其他设备登录，这里被挤下线'**
  String get sessionCauseOtherDevice;

  /// No description provided for @sessionCauseDeviceRemoved.
  ///
  /// In zh, this message translates to:
  /// **'在「登录设备管理」里删除了这台设备'**
  String get sessionCauseDeviceRemoved;

  /// No description provided for @sessionCausePassword.
  ///
  /// In zh, this message translates to:
  /// **'修改了账号密码'**
  String get sessionCausePassword;

  /// No description provided for @sessionCauseExpired.
  ///
  /// In zh, this message translates to:
  /// **'登录超过了有效期'**
  String get sessionCauseExpired;

  /// No description provided for @loginAgain.
  ///
  /// In zh, this message translates to:
  /// **'重新登录'**
  String get loginAgain;

  /// No description provided for @later.
  ///
  /// In zh, this message translates to:
  /// **'稍后'**
  String get later;

  /// No description provided for @ok.
  ///
  /// In zh, this message translates to:
  /// **'确定'**
  String get ok;

  /// No description provided for @likedSongs.
  ///
  /// In zh, this message translates to:
  /// **'我喜欢'**
  String get likedSongs;

  /// No description provided for @recentPlays.
  ///
  /// In zh, this message translates to:
  /// **'最近播放'**
  String get recentPlays;

  /// No description provided for @myPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'我的歌单'**
  String get myPlaylists;

  /// No description provided for @mineStats.
  ///
  /// In zh, this message translates to:
  /// **'{playlists} 个歌单 · 喜欢 {liked} 首'**
  String mineStats(int playlists, int liked);

  /// No description provided for @playlistsCreated.
  ///
  /// In zh, this message translates to:
  /// **'创建的'**
  String get playlistsCreated;

  /// No description provided for @playlistsCollected.
  ///
  /// In zh, this message translates to:
  /// **'收藏的'**
  String get playlistsCollected;

  /// No description provided for @shufflePlay.
  ///
  /// In zh, this message translates to:
  /// **'随机播放'**
  String get shufflePlay;

  /// No description provided for @seeAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get seeAll;

  /// No description provided for @refresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get refresh;

  /// No description provided for @renamePlaylist.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get renamePlaylist;

  /// No description provided for @deletePlaylist.
  ///
  /// In zh, this message translates to:
  /// **'删除歌单'**
  String get deletePlaylist;

  /// No description provided for @favPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'收藏'**
  String get favPlaylist;

  /// No description provided for @unfavPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'取消收藏'**
  String get unfavPlaylist;

  /// No description provided for @playlistFaved.
  ///
  /// In zh, this message translates to:
  /// **'已收藏歌单'**
  String get playlistFaved;

  /// No description provided for @playlistUnfaved.
  ///
  /// In zh, this message translates to:
  /// **'已取消收藏歌单'**
  String get playlistUnfaved;

  /// No description provided for @delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get delete;

  /// No description provided for @playlistNameHint.
  ///
  /// In zh, this message translates to:
  /// **'歌单名'**
  String get playlistNameHint;

  /// No description provided for @deletePlaylistConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除歌单「{name}」吗？删除后无法恢复。'**
  String deletePlaylistConfirm(String name);

  /// No description provided for @playlistRenamed.
  ///
  /// In zh, this message translates to:
  /// **'已重命名'**
  String get playlistRenamed;

  /// No description provided for @playlistDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除歌单'**
  String get playlistDeleted;

  /// No description provided for @nothingPlaying.
  ///
  /// In zh, this message translates to:
  /// **'还没有在播放的歌'**
  String get nothingPlaying;

  /// No description provided for @searchKindSong.
  ///
  /// In zh, this message translates to:
  /// **'歌曲'**
  String get searchKindSong;

  /// No description provided for @searchKindSinger.
  ///
  /// In zh, this message translates to:
  /// **'歌手'**
  String get searchKindSinger;

  /// No description provided for @searchKindAlbum.
  ///
  /// In zh, this message translates to:
  /// **'专辑'**
  String get searchKindAlbum;

  /// No description provided for @searchKindPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'歌单'**
  String get searchKindPlaylist;

  /// No description provided for @searchKindVideo.
  ///
  /// In zh, this message translates to:
  /// **'视频'**
  String get searchKindVideo;

  /// No description provided for @recentKindRadar.
  ///
  /// In zh, this message translates to:
  /// **'音乐雷达'**
  String get recentKindRadar;

  /// No description provided for @recentKindAudiobook.
  ///
  /// In zh, this message translates to:
  /// **'有声'**
  String get recentKindAudiobook;

  /// No description provided for @searchKindLyric.
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get searchKindLyric;

  /// No description provided for @searchTotalItems.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 个结果'**
  String searchTotalItems(int count);

  /// No description provided for @singerStats.
  ///
  /// In zh, this message translates to:
  /// **'{songs} 首歌 · {albums} 张专辑'**
  String singerStats(int songs, int albums);

  /// No description provided for @searchKindUser.
  ///
  /// In zh, this message translates to:
  /// **'用户'**
  String get searchKindUser;

  /// No description provided for @searchHistory.
  ///
  /// In zh, this message translates to:
  /// **'最近搜索'**
  String get searchHistory;

  /// No description provided for @searchHistoryClear.
  ///
  /// In zh, this message translates to:
  /// **'清空最近搜索'**
  String get searchHistoryClear;

  /// No description provided for @searchHistoryClearConfirm.
  ///
  /// In zh, this message translates to:
  /// **'清空所有最近搜索？'**
  String get searchHistoryClearConfirm;

  /// No description provided for @mvUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'这个视频暂时无法播放'**
  String get mvUnavailable;

  /// No description provided for @watchMv.
  ///
  /// In zh, this message translates to:
  /// **'观看 MV'**
  String get watchMv;

  /// No description provided for @findSimilarSongs.
  ///
  /// In zh, this message translates to:
  /// **'查找相似歌曲'**
  String get findSimilarSongs;

  /// No description provided for @similarSongsTitle.
  ///
  /// In zh, this message translates to:
  /// **'与《{name}》相似的歌曲'**
  String similarSongsTitle(String name);

  /// No description provided for @userFansFollows.
  ///
  /// In zh, this message translates to:
  /// **'粉丝 {fans} · 关注 {follows}'**
  String userFansFollows(String fans, String follows);

  /// No description provided for @userBriefStats.
  ///
  /// In zh, this message translates to:
  /// **'粉丝 {fans} · 歌单 {count}'**
  String userBriefStats(String fans, int count);

  /// No description provided for @userPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'歌单 {count}'**
  String userPlaylists(int count);

  /// No description provided for @userNoPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'没有公开的歌单'**
  String get userNoPlaylists;

  /// No description provided for @userFans.
  ///
  /// In zh, this message translates to:
  /// **'粉丝 {fans}'**
  String userFans(String fans);

  /// No description provided for @singerFeatured.
  ///
  /// In zh, this message translates to:
  /// **'精选'**
  String get singerFeatured;

  /// No description provided for @singerSelectedAlbums.
  ///
  /// In zh, this message translates to:
  /// **'精选专辑'**
  String get singerSelectedAlbums;

  /// No description provided for @follow.
  ///
  /// In zh, this message translates to:
  /// **'关注'**
  String get follow;

  /// No description provided for @followed.
  ///
  /// In zh, this message translates to:
  /// **'已关注'**
  String get followed;

  /// No description provided for @createPlaylist.
  ///
  /// In zh, this message translates to:
  /// **'新建歌单'**
  String get createPlaylist;

  /// No description provided for @create.
  ///
  /// In zh, this message translates to:
  /// **'创建'**
  String get create;

  /// No description provided for @playlistSyncHint.
  ///
  /// In zh, this message translates to:
  /// **'会同步到你的 QQ 音乐账号'**
  String get playlistSyncHint;

  /// No description provided for @playlistCreated.
  ///
  /// In zh, this message translates to:
  /// **'已新建歌单'**
  String get playlistCreated;

  /// No description provided for @savedPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'收藏歌单'**
  String get savedPlaylists;

  /// No description provided for @savedAlbums.
  ///
  /// In zh, this message translates to:
  /// **'收藏专辑'**
  String get savedAlbums;

  /// No description provided for @userPrivate.
  ///
  /// In zh, this message translates to:
  /// **'内容未公开'**
  String get userPrivate;

  /// No description provided for @noItems.
  ///
  /// In zh, this message translates to:
  /// **'暂无内容'**
  String get noItems;

  /// No description provided for @newest.
  ///
  /// In zh, this message translates to:
  /// **'最新'**
  String get newest;

  /// No description provided for @hottest.
  ///
  /// In zh, this message translates to:
  /// **'最热'**
  String get hottest;

  /// No description provided for @userLikes.
  ///
  /// In zh, this message translates to:
  /// **'我喜欢'**
  String get userLikes;

  /// No description provided for @singerAbout.
  ///
  /// In zh, this message translates to:
  /// **'详情'**
  String get singerAbout;

  /// No description provided for @singerBio.
  ///
  /// In zh, this message translates to:
  /// **'简介'**
  String get singerBio;

  /// No description provided for @singerGuard.
  ///
  /// In zh, this message translates to:
  /// **'守护'**
  String get singerGuard;

  /// No description provided for @statFans.
  ///
  /// In zh, this message translates to:
  /// **'粉丝'**
  String get statFans;

  /// No description provided for @statFollows.
  ///
  /// In zh, this message translates to:
  /// **'关注'**
  String get statFollows;

  /// No description provided for @statPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'歌单'**
  String get statPlaylists;

  /// No description provided for @showMore.
  ///
  /// In zh, this message translates to:
  /// **'展开'**
  String get showMore;

  /// No description provided for @showLess.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get showLess;

  /// No description provided for @showPicture.
  ///
  /// In zh, this message translates to:
  /// **'显示图片'**
  String get showPicture;

  /// No description provided for @hidePicture.
  ///
  /// In zh, this message translates to:
  /// **'隐藏图片'**
  String get hidePicture;

  /// No description provided for @durationHoursMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时 {minutes} 分'**
  String durationHoursMinutes(int hours, int minutes);

  /// No description provided for @durationMinutes.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分钟'**
  String durationMinutes(int minutes);

  /// No description provided for @filterFound.
  ///
  /// In zh, this message translates to:
  /// **'找到 {count} 首'**
  String filterFound(int count);

  /// No description provided for @playFiltered.
  ///
  /// In zh, this message translates to:
  /// **'播放这 {count} 首'**
  String playFiltered(int count);

  /// No description provided for @featuredVideos.
  ///
  /// In zh, this message translates to:
  /// **'精选视频'**
  String get featuredVideos;

  /// No description provided for @alsoListening.
  ///
  /// In zh, this message translates to:
  /// **'听「{name}」的也在听'**
  String alsoListening(String name);

  /// No description provided for @relatedPlaylists.
  ///
  /// In zh, this message translates to:
  /// **'相关歌单'**
  String get relatedPlaylists;

  /// No description provided for @anotherBatch.
  ///
  /// In zh, this message translates to:
  /// **'换一批'**
  String get anotherBatch;

  /// No description provided for @sleepTimer.
  ///
  /// In zh, this message translates to:
  /// **'定时关闭'**
  String get sleepTimer;

  /// No description provided for @sleepTimerUntil.
  ///
  /// In zh, this message translates to:
  /// **'{time} 停止播放'**
  String sleepTimerUntil(String time);

  /// No description provided for @sleepTimerWaiting.
  ///
  /// In zh, this message translates to:
  /// **'这首放完后停止'**
  String get sleepTimerWaiting;

  /// No description provided for @sleepTimerWaitingShort.
  ///
  /// In zh, this message translates to:
  /// **'播完停'**
  String get sleepTimerWaitingShort;

  /// No description provided for @sleepTimerDuration.
  ///
  /// In zh, this message translates to:
  /// **'时长'**
  String get sleepTimerDuration;

  /// No description provided for @sleepTimerStart.
  ///
  /// In zh, this message translates to:
  /// **'开始'**
  String get sleepTimerStart;

  /// No description provided for @sleepAfterSong.
  ///
  /// In zh, this message translates to:
  /// **'播完整首再停止'**
  String get sleepAfterSong;

  /// No description provided for @sleepAfterSongHint.
  ///
  /// In zh, this message translates to:
  /// **'到点时正在放的歌会放完再暂停'**
  String get sleepAfterSongHint;

  /// No description provided for @sleepTimerOff.
  ///
  /// In zh, this message translates to:
  /// **'关闭定时'**
  String get sleepTimerOff;

  /// No description provided for @close.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get close;

  /// No description provided for @settingsAbout.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get settingsAbout;

  /// No description provided for @checkUpdate.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get checkUpdate;

  /// No description provided for @currentVersion.
  ///
  /// In zh, this message translates to:
  /// **'当前版本 {version}'**
  String currentVersion(String version);

  /// No description provided for @updateChecking.
  ///
  /// In zh, this message translates to:
  /// **'正在检查…'**
  String get updateChecking;

  /// No description provided for @upToDate.
  ///
  /// In zh, this message translates to:
  /// **'已是最新'**
  String get upToDate;

  /// No description provided for @updateCheckFailed.
  ///
  /// In zh, this message translates to:
  /// **'检查更新失败，稍后再试'**
  String get updateCheckFailed;

  /// No description provided for @updatePreview.
  ///
  /// In zh, this message translates to:
  /// **'接收预览版更新'**
  String get updatePreview;

  /// No description provided for @updatePreviewHint.
  ///
  /// In zh, this message translates to:
  /// **'测试版也会提醒，可能不稳定'**
  String get updatePreviewHint;

  /// No description provided for @updateMirror.
  ///
  /// In zh, this message translates to:
  /// **'通过镜像下载更新'**
  String get updateMirror;

  /// No description provided for @updateMirrorHint.
  ///
  /// In zh, this message translates to:
  /// **'打开后不连接 GitHub，全部走镜像'**
  String get updateMirrorHint;

  /// No description provided for @updateAvailable.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本 {version}'**
  String updateAvailable(String version);

  /// No description provided for @updatePreviewBadge.
  ///
  /// In zh, this message translates to:
  /// **'预览版'**
  String get updatePreviewBadge;

  /// No description provided for @updateCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前 {version}'**
  String updateCurrent(String version);

  /// No description provided for @updateDate.
  ///
  /// In zh, this message translates to:
  /// **'{date} 发布'**
  String updateDate(String date);

  /// No description provided for @updateInstaller.
  ///
  /// In zh, this message translates to:
  /// **'安装包'**
  String get updateInstaller;

  /// No description provided for @updateInstallerHint.
  ///
  /// In zh, this message translates to:
  /// **'运行安装程序覆盖更新'**
  String get updateInstallerHint;

  /// No description provided for @updateArchive.
  ///
  /// In zh, this message translates to:
  /// **'压缩包'**
  String get updateArchive;

  /// No description provided for @updateArchiveHint.
  ///
  /// In zh, this message translates to:
  /// **'退出后自动替换文件'**
  String get updateArchiveHint;

  /// No description provided for @updateNow.
  ///
  /// In zh, this message translates to:
  /// **'立即更新'**
  String get updateNow;

  /// No description provided for @updateSkip.
  ///
  /// In zh, this message translates to:
  /// **'跳过这个版本'**
  String get updateSkip;

  /// No description provided for @updateDownloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载 {version}'**
  String updateDownloading(String version);

  /// No description provided for @updateDownloadingHint.
  ///
  /// In zh, this message translates to:
  /// **'下载完会自动校验并安装'**
  String get updateDownloadingHint;

  /// No description provided for @updateConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接下载源…'**
  String get updateConnecting;

  /// No description provided for @updateSource.
  ///
  /// In zh, this message translates to:
  /// **'下载源：{source}'**
  String updateSource(String source);

  /// No description provided for @updateFailed.
  ///
  /// In zh, this message translates to:
  /// **'更新失败'**
  String get updateFailed;

  /// No description provided for @updateNetworkFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能下载下来。检查网络后重试，或在设置里切换镜像。'**
  String get updateNetworkFailed;

  /// No description provided for @updateCorrupted.
  ///
  /// In zh, this message translates to:
  /// **'文件校验没通过，可能是下载源出了问题。没有安装任何东西。'**
  String get updateCorrupted;

  /// No description provided for @updateNotWritable.
  ///
  /// In zh, this message translates to:
  /// **'没有权限替换程序目录里的文件，请改用安装包。'**
  String get updateNotWritable;

  /// No description provided for @updateInstallFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能打开安装程序。'**
  String get updateInstallFailed;

  /// No description provided for @updateUseInstaller.
  ///
  /// In zh, this message translates to:
  /// **'改用安装包'**
  String get updateUseInstaller;

  /// No description provided for @updateOpenBrowser.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器中下载'**
  String get updateOpenBrowser;

  /// No description provided for @download.
  ///
  /// In zh, this message translates to:
  /// **'下载'**
  String get download;

  /// No description provided for @downloaded.
  ///
  /// In zh, this message translates to:
  /// **'已下载'**
  String get downloaded;

  /// No description provided for @downloading.
  ///
  /// In zh, this message translates to:
  /// **'下载中'**
  String get downloading;

  /// No description provided for @downloadQueued.
  ///
  /// In zh, this message translates to:
  /// **'等待下载'**
  String get downloadQueued;

  /// No description provided for @downloadPaused.
  ///
  /// In zh, this message translates to:
  /// **'已暂停'**
  String get downloadPaused;

  /// No description provided for @downloadFailed.
  ///
  /// In zh, this message translates to:
  /// **'下载失败'**
  String get downloadFailed;

  /// No description provided for @downloadAdded.
  ///
  /// In zh, this message translates to:
  /// **'已加入下载'**
  String get downloadAdded;

  /// No description provided for @downloadQuality.
  ///
  /// In zh, this message translates to:
  /// **'选择下载音质'**
  String get downloadQuality;

  /// No description provided for @downloadWavHint.
  ///
  /// In zh, this message translates to:
  /// **'存成 WAV，文件比较大'**
  String get downloadWavHint;

  /// No description provided for @downloadOtherQuality.
  ///
  /// In zh, this message translates to:
  /// **'换个音质重新下载'**
  String get downloadOtherQuality;

  /// No description provided for @downloadRetry.
  ///
  /// In zh, this message translates to:
  /// **'重新下载'**
  String get downloadRetry;

  /// No description provided for @deleteDownload.
  ///
  /// In zh, this message translates to:
  /// **'删除下载'**
  String get deleteDownload;

  /// No description provided for @cancelDownload.
  ///
  /// In zh, this message translates to:
  /// **'取消下载'**
  String get cancelDownload;

  /// No description provided for @deleteDownloadConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除「{name}」下载的歌曲文件和歌词？'**
  String deleteDownloadConfirm(String name);

  /// No description provided for @downloadDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除'**
  String get downloadDeleted;

  /// No description provided for @downloadDir.
  ///
  /// In zh, this message translates to:
  /// **'下载位置'**
  String get downloadDir;

  /// No description provided for @downloadDirAndroid.
  ///
  /// In zh, this message translates to:
  /// **'系统「音乐/Kanade」文件夹'**
  String get downloadDirAndroid;

  /// No description provided for @settingsDownloads.
  ///
  /// In zh, this message translates to:
  /// **'下载'**
  String get settingsDownloads;

  /// No description provided for @downloadPauseAll.
  ///
  /// In zh, this message translates to:
  /// **'全部暂停'**
  String get downloadPauseAll;

  /// No description provided for @downloadResumeAll.
  ///
  /// In zh, this message translates to:
  /// **'全部开始'**
  String get downloadResumeAll;

  /// No description provided for @downloadPause.
  ///
  /// In zh, this message translates to:
  /// **'暂停'**
  String get downloadPause;

  /// No description provided for @downloadResume.
  ///
  /// In zh, this message translates to:
  /// **'继续'**
  String get downloadResume;

  /// No description provided for @downloadWaitingWifi.
  ///
  /// In zh, this message translates to:
  /// **'等待 Wi-Fi'**
  String get downloadWaitingWifi;

  /// No description provided for @downloadEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有正在下载的歌'**
  String get downloadEmpty;

  /// No description provided for @downloadedEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有下载过歌'**
  String get downloadedEmpty;

  /// No description provided for @downloadConcurrency.
  ///
  /// In zh, this message translates to:
  /// **'同时下载'**
  String get downloadConcurrency;

  /// No description provided for @downloadConcurrencyValue.
  ///
  /// In zh, this message translates to:
  /// **'{count} 首'**
  String downloadConcurrencyValue(int count);

  /// No description provided for @downloadWifiOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅 Wi-Fi 下载'**
  String get downloadWifiOnly;

  /// No description provided for @downloadWifiOnlyHint.
  ///
  /// In zh, this message translates to:
  /// **'用流量时先排队，连上 Wi-Fi 再下'**
  String get downloadWifiOnlyHint;

  /// No description provided for @restoreDownloads.
  ///
  /// In zh, this message translates to:
  /// **'恢复已下载的歌'**
  String get restoreDownloads;

  /// No description provided for @restoreDownloadsHint.
  ///
  /// In zh, this message translates to:
  /// **'重装后找回下载文件夹里的歌，不是 Kanade 下载的当作本地歌'**
  String get restoreDownloadsHint;

  /// No description provided for @restoreDownloadsDone.
  ///
  /// In zh, this message translates to:
  /// **'已恢复 {count} 首'**
  String restoreDownloadsDone(int count);

  /// No description provided for @restoreDownloadsNone.
  ///
  /// In zh, this message translates to:
  /// **'没有找到需要恢复的歌'**
  String get restoreDownloadsNone;

  /// No description provided for @restoreDownloadsDenied.
  ///
  /// In zh, this message translates to:
  /// **'没有授权下载文件夹，无法恢复'**
  String get restoreDownloadsDenied;

  /// No description provided for @localSongUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'本地歌曲不支持这个操作'**
  String get localSongUnsupported;

  /// No description provided for @selectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 首'**
  String selectedCount(int count);

  /// No description provided for @selectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get selectAll;

  /// No description provided for @selectNone.
  ///
  /// In zh, this message translates to:
  /// **'取消全选'**
  String get selectNone;

  /// No description provided for @likeSongsConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将 {count} 首歌加入我喜欢？'**
  String likeSongsConfirm(int count);

  /// No description provided for @unlikeSongsConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将 {count} 首歌从我喜欢中移除？'**
  String unlikeSongsConfirm(int count);

  /// No description provided for @playNextSongsConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将 {count} 首歌加到下一首播放？'**
  String playNextSongsConfirm(int count);

  /// No description provided for @multiSelect.
  ///
  /// In zh, this message translates to:
  /// **'多选'**
  String get multiSelect;

  /// No description provided for @downloadAll.
  ///
  /// In zh, this message translates to:
  /// **'全部下载'**
  String get downloadAll;

  /// No description provided for @downloadBatchHint.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 首，没有这个音质的自动降一档'**
  String downloadBatchHint(int count);

  /// No description provided for @downloadLyrics.
  ///
  /// In zh, this message translates to:
  /// **'歌词'**
  String get downloadLyrics;

  /// No description provided for @downloadLyricsLrc.
  ///
  /// In zh, this message translates to:
  /// **'LRC 文件'**
  String get downloadLyricsLrc;

  /// No description provided for @downloadLyricsEmbed.
  ///
  /// In zh, this message translates to:
  /// **'写进歌曲'**
  String get downloadLyricsEmbed;

  /// No description provided for @downloadLyricsLrcHint.
  ///
  /// In zh, this message translates to:
  /// **'另存一个和歌曲同名的 .lrc 文件'**
  String get downloadLyricsLrcHint;

  /// No description provided for @downloadLyricsEmbedHint.
  ///
  /// In zh, this message translates to:
  /// **'写进歌曲文件的标签里，不另存文件'**
  String get downloadLyricsEmbedHint;

  /// No description provided for @deleteDownloadedSong.
  ///
  /// In zh, this message translates to:
  /// **'删除歌曲'**
  String get deleteDownloadedSong;

  /// No description provided for @cancelDownloadConfirm.
  ///
  /// In zh, this message translates to:
  /// **'取消下载「{name}」？已经下了的部分会删掉。'**
  String cancelDownloadConfirm(String name);

  /// No description provided for @keepDownload.
  ///
  /// In zh, this message translates to:
  /// **'不取消'**
  String get keepDownload;

  /// No description provided for @dislike.
  ///
  /// In zh, this message translates to:
  /// **'不喜欢'**
  String get dislike;

  /// No description provided for @dislikeChoose.
  ///
  /// In zh, this message translates to:
  /// **'选择不喜欢的内容'**
  String get dislikeChoose;

  /// No description provided for @dislikeSong.
  ///
  /// In zh, this message translates to:
  /// **'不喜欢歌曲：{name}'**
  String dislikeSong(String name);

  /// No description provided for @dislikeSinger.
  ///
  /// In zh, this message translates to:
  /// **'不喜欢歌手：{name}'**
  String dislikeSinger(String name);

  /// No description provided for @dislikedSong.
  ///
  /// In zh, this message translates to:
  /// **'以后不再推荐这首歌'**
  String get dislikedSong;

  /// No description provided for @dislikedSinger.
  ///
  /// In zh, this message translates to:
  /// **'以后不再推荐这位歌手的歌'**
  String get dislikedSinger;

  /// No description provided for @dislikeList.
  ///
  /// In zh, this message translates to:
  /// **'不喜欢列表'**
  String get dislikeList;

  /// No description provided for @dislikeListHint.
  ///
  /// In zh, this message translates to:
  /// **'查看或撤销不喜欢的歌曲和歌手'**
  String get dislikeListHint;

  /// No description provided for @dislikeSongsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有不喜欢的歌曲'**
  String get dislikeSongsEmpty;

  /// No description provided for @dislikeSingersEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有不喜欢的歌手'**
  String get dislikeSingersEmpty;

  /// No description provided for @dislikeCancel.
  ///
  /// In zh, this message translates to:
  /// **'撤销'**
  String get dislikeCancel;

  /// No description provided for @dislikeCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已撤销'**
  String get dislikeCancelled;

  /// No description provided for @settingsDesktop.
  ///
  /// In zh, this message translates to:
  /// **'桌面'**
  String get settingsDesktop;

  /// No description provided for @closeAction.
  ///
  /// In zh, this message translates to:
  /// **'关闭窗口时'**
  String get closeAction;

  /// No description provided for @closeActionAsk.
  ///
  /// In zh, this message translates to:
  /// **'每次询问'**
  String get closeActionAsk;

  /// No description provided for @closeToTray.
  ///
  /// In zh, this message translates to:
  /// **'最小化到托盘'**
  String get closeToTray;

  /// No description provided for @closeExit.
  ///
  /// In zh, this message translates to:
  /// **'退出 Kanade'**
  String get closeExit;

  /// No description provided for @closeAskTitle.
  ///
  /// In zh, this message translates to:
  /// **'关闭窗口'**
  String get closeAskTitle;

  /// No description provided for @closeAskMessage.
  ///
  /// In zh, this message translates to:
  /// **'最小化到托盘后，歌会在后台继续放'**
  String get closeAskMessage;

  /// No description provided for @closeAskRemember.
  ///
  /// In zh, this message translates to:
  /// **'不再询问'**
  String get closeAskRemember;

  /// No description provided for @trayShowWindow.
  ///
  /// In zh, this message translates to:
  /// **'显示窗口'**
  String get trayShowWindow;

  /// No description provided for @trayExit.
  ///
  /// In zh, this message translates to:
  /// **'退出'**
  String get trayExit;

  /// No description provided for @autostart.
  ///
  /// In zh, this message translates to:
  /// **'开机自动启动'**
  String get autostart;

  /// No description provided for @autostartHint.
  ///
  /// In zh, this message translates to:
  /// **'开机后待在托盘里，不弹出窗口'**
  String get autostartHint;

  /// No description provided for @hotkeys.
  ///
  /// In zh, this message translates to:
  /// **'全局快捷键'**
  String get hotkeys;

  /// No description provided for @hotkeysHint.
  ///
  /// In zh, this message translates to:
  /// **'在别的窗口里也能用快捷键控制播放'**
  String get hotkeysHint;

  /// No description provided for @hotkeyToggle.
  ///
  /// In zh, this message translates to:
  /// **'播放/暂停'**
  String get hotkeyToggle;

  /// No description provided for @hotkeyVolumeUp.
  ///
  /// In zh, this message translates to:
  /// **'音量加'**
  String get hotkeyVolumeUp;

  /// No description provided for @hotkeyVolumeDown.
  ///
  /// In zh, this message translates to:
  /// **'音量减'**
  String get hotkeyVolumeDown;

  /// No description provided for @hotkeyLike.
  ///
  /// In zh, this message translates to:
  /// **'喜欢/取消喜欢当前歌曲'**
  String get hotkeyLike;

  /// No description provided for @hotkeyWindow.
  ///
  /// In zh, this message translates to:
  /// **'显示/隐藏窗口'**
  String get hotkeyWindow;

  /// No description provided for @hotkeyNone.
  ///
  /// In zh, this message translates to:
  /// **'未设置'**
  String get hotkeyNone;

  /// No description provided for @hotkeyTaken.
  ///
  /// In zh, this message translates to:
  /// **'已被占用'**
  String get hotkeyTaken;

  /// No description provided for @hotkeyRecordTitle.
  ///
  /// In zh, this message translates to:
  /// **'按下新的组合键'**
  String get hotkeyRecordTitle;

  /// No description provided for @hotkeyRecordHint.
  ///
  /// In zh, this message translates to:
  /// **'至少按住 Ctrl、Alt、Shift 中的两个，按 Esc 取消'**
  String get hotkeyRecordHint;

  /// No description provided for @hotkeyClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get hotkeyClear;

  /// No description provided for @hotkeyRestoreDefault.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get hotkeyRestoreDefault;

  /// No description provided for @hotkeyLyrics.
  ///
  /// In zh, this message translates to:
  /// **'打开/关闭桌面歌词'**
  String get hotkeyLyrics;

  /// No description provided for @desktopLyrics.
  ///
  /// In zh, this message translates to:
  /// **'桌面歌词'**
  String get desktopLyrics;

  /// No description provided for @desktopLyricsHint.
  ///
  /// In zh, this message translates to:
  /// **'在所有窗口上面显示歌词'**
  String get desktopLyricsHint;

  /// No description provided for @desktopLyricsLock.
  ///
  /// In zh, this message translates to:
  /// **'锁定桌面歌词'**
  String get desktopLyricsLock;

  /// No description provided for @desktopLyricsLockHint.
  ///
  /// In zh, this message translates to:
  /// **'锁定后鼠标会穿过歌词；停在歌词上点小锁即可解锁'**
  String get desktopLyricsLockHint;

  /// No description provided for @desktopLyricsSung.
  ///
  /// In zh, this message translates to:
  /// **'已唱颜色'**
  String get desktopLyricsSung;

  /// No description provided for @desktopLyricsUnsung.
  ///
  /// In zh, this message translates to:
  /// **'未唱颜色'**
  String get desktopLyricsUnsung;

  /// No description provided for @desktopLyricsLines.
  ///
  /// In zh, this message translates to:
  /// **'行数'**
  String get desktopLyricsLines;

  /// No description provided for @desktopLyricsDouble.
  ///
  /// In zh, this message translates to:
  /// **'两行交替'**
  String get desktopLyricsDouble;

  /// No description provided for @desktopLyricsSingle.
  ///
  /// In zh, this message translates to:
  /// **'单行'**
  String get desktopLyricsSingle;

  /// No description provided for @desktopLyricsOutline.
  ///
  /// In zh, this message translates to:
  /// **'文字描边'**
  String get desktopLyricsOutline;

  /// No description provided for @desktopLyricsAlign.
  ///
  /// In zh, this message translates to:
  /// **'对齐'**
  String get desktopLyricsAlign;

  /// No description provided for @alignLeft.
  ///
  /// In zh, this message translates to:
  /// **'左对齐'**
  String get alignLeft;

  /// No description provided for @alignCenter.
  ///
  /// In zh, this message translates to:
  /// **'居中'**
  String get alignCenter;

  /// No description provided for @alignRight.
  ///
  /// In zh, this message translates to:
  /// **'右对齐'**
  String get alignRight;

  /// No description provided for @alignStagger.
  ///
  /// In zh, this message translates to:
  /// **'错开'**
  String get alignStagger;

  /// No description provided for @desktopLyricsShow.
  ///
  /// In zh, this message translates to:
  /// **'打开桌面歌词'**
  String get desktopLyricsShow;

  /// No description provided for @desktopLyricsHide.
  ///
  /// In zh, this message translates to:
  /// **'关闭桌面歌词'**
  String get desktopLyricsHide;

  /// No description provided for @desktopLyricsUnlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁桌面歌词'**
  String get desktopLyricsUnlock;

  /// No description provided for @colorLime.
  ///
  /// In zh, this message translates to:
  /// **'柠檬绿'**
  String get colorLime;

  /// No description provided for @colorWhite.
  ///
  /// In zh, this message translates to:
  /// **'白色'**
  String get colorWhite;

  /// No description provided for @colorBlue.
  ///
  /// In zh, this message translates to:
  /// **'天蓝'**
  String get colorBlue;

  /// No description provided for @colorPink.
  ///
  /// In zh, this message translates to:
  /// **'樱粉'**
  String get colorPink;

  /// No description provided for @colorOrange.
  ///
  /// In zh, this message translates to:
  /// **'橙色'**
  String get colorOrange;

  /// No description provided for @colorPurple.
  ///
  /// In zh, this message translates to:
  /// **'淡紫'**
  String get colorPurple;

  /// No description provided for @colorCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义…'**
  String get colorCustom;

  /// No description provided for @colorHue.
  ///
  /// In zh, this message translates to:
  /// **'色相'**
  String get colorHue;

  /// No description provided for @colorSaturation.
  ///
  /// In zh, this message translates to:
  /// **'饱和度'**
  String get colorSaturation;

  /// No description provided for @colorBrightness.
  ///
  /// In zh, this message translates to:
  /// **'亮度'**
  String get colorBrightness;

  /// No description provided for @floatingLyrics.
  ///
  /// In zh, this message translates to:
  /// **'悬浮歌词'**
  String get floatingLyrics;

  /// No description provided for @floatingLyricsHint.
  ///
  /// In zh, this message translates to:
  /// **'离开 Kanade 后浮在其他应用上面'**
  String get floatingLyricsHint;

  /// No description provided for @floatingLyricsNoPermission.
  ///
  /// In zh, this message translates to:
  /// **'需要允许 Kanade 显示在其他应用上层，点这里去打开'**
  String get floatingLyricsNoPermission;

  /// No description provided for @floatingLyricsLock.
  ///
  /// In zh, this message translates to:
  /// **'锁定悬浮歌词'**
  String get floatingLyricsLock;

  /// No description provided for @floatingLyricsLockHint.
  ///
  /// In zh, this message translates to:
  /// **'锁定后点击会穿过歌词；在通知栏点“解锁悬浮歌词”即可解锁'**
  String get floatingLyricsLockHint;

  /// No description provided for @floatingLyricsUnlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁悬浮歌词'**
  String get floatingLyricsUnlock;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
