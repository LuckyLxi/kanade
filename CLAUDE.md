# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

@AGENTS.md

AGENTS.md (imported above) covers the commands, capture scripts, style, testing, commit and change-scope rules. This file adds the architecture you only see after reading several files.

## Architecture

### Dart ↔ Rust boundary

- `rust/src/api/music.rs` is the only Rust surface Dart calls (via flutter_rust_bridge 2.13.0, configured in `flutter_rust_bridge.yaml`: `rust_input: crate::api`, output `lib/src/rust`). Each function is a thin wrapper around `crate::qq::*` (or `crate::update` for app updates). Shared data types live in `rust/src/api/types.rs`.
- Every API error passes through `api_error()`, which maps it to an `ApiError` code (`rust/src/api/error.rs`; its `Display`/`From` impls sit in `crate::qq::error` so frb doesn't scan them) that Dart translates, and calls `client::suspect_session()` when the server rejects auth. New API functions should use the same `.map_err(api_error)` pattern.
- Rust pushes events to Dart through frb `StreamSink` parameters (`watch_downloads`, `watch_session_end`, update progress, device-capture PCM).
- After changing anything in `rust/src/api/`, run `flutter_rust_bridge_codegen generate`. Dart imports the generated code as `src/rust/api/music.dart as api`.
- `rust/src/qq/client.rs` is the single place for the network client, login session (`Session`: uin/musickey/login_type) and request signing (`sign.rs`). `store.rs` is one SQLite DB (`kanade.db` in the app support dir) that holds API response cache, song cache index and key-value prefs, login included. The stored login is sealed by `secret.rs` (DPAPI on Windows; on Android AES-GCM with a Keystore-derived key that `SessionKey.kt` hands to Rust before the Flutter engine loads the library), so a `kanade.db` moved to another Windows user or device reads as logged out.
- Upstream endpoints return songs in several JSON shapes; `rust/src/qq/parse.rs` normalizes them into `api::types`. Reuse its song parsing for new endpoints instead of reading fields by hand.

### Startup and state

- `lib/main.dart` → `initApp()` in `lib/app.dart`: MediaKit, `RustLib.init()`, window setup, `api.initCore(dataDir)`, glass shader warm-up, and `StartupCover.load` (the current song's cover saved to disk so the player bar has it on the first frame; `DisplayMetadata` saves it on song change). Integration tests call the same `initApp` with a copied data dir (`integration_test/harness.dart` `initTestApp`) so they never touch the live `kanade.db`.
- `api.initCore` opens the SQLite store, the download stage and the audio cache. Init is composed there in the API layer, not in `client.rs`.
- State uses `provider` `ChangeNotifier`s wired in `AppProviders`: `LocaleController`, `ThemeController`, `LyricSettings`, `DesktopSettings`, `LyricsWindowSettings`, `AuthController`, `LibraryController` (liked songs, eager), `AudioSettings`, `PlayerController`, `DownloadController`. Once they exist, `_MediaSessionHost` attaches `MediaSession` (SMTC on Windows, `audio_service` on Android) and `DesktopIntegration`; integration tests skip both.

### Playback

`PlayerController` (`lib/player/player_controller.dart`) owns the queue, playback state and a media_kit `Player`. Android and Windows both run it in the UI engine; on Android that engine is the one `audio_service` creates and caches, so it keeps playing after the activity goes away (the media button can also start it headless, which runs the full `main()`).

- Volume, song fade, float output, volume normalization and the equalizer live in `AudioSettings` (`lib/settings/audio_settings.dart`), which only stores the values and their prefs; `PlayerController` listens to it and applies just what changed, so slider drags don't rebuild widgets watching the player.
- The queue and position persist through `PlayerSessionStore` (prefs `last_session` / `last_session_queue` / `last_session_round`; the queue is rewritten only when it is replaced), and smart shuffle ordering comes from `smart_shuffle.dart` (play history scoring, singer spacing). Recommendations mixed into 我喜欢 come from `liked_recommend.dart`.
- `PlayerController` delegates to helpers: `MpvAudioEffects` (`audio_effects.dart`) adds and removes float output and the equalizer as mpv `af` filters labelled `@kanade*` through `native.command`, and sets volume normalization through mpv's `replaygain-fallback` property (this libmpv has no ffmpeg `volume` filter); `VolumeFade` (`volume_fade.dart`) multiplies fade-in/out on top of the user's volume; `PlayLogRecorder` (`play_log_recorder.dart`) writes the local play log that smart shuffle scores, and forgets a skip when the user goes straight back to it; `LikedRecommender` (`liked_recommender.dart`) counts liked songs heard and picks the recommendations to insert into 我喜欢, while the controller inserts them and drops stale ones; `SmartShuffleRounds` (`smart_shuffle_rounds.dart`) builds, takes from and refills the smart shuffle round, while the controller decides whether a finished build still counts; `RadioFeed` (`radio_feed.dart`) fetches radio batches and remembers the page for the saved session; `SleepTimer` (`sleep_timer.dart`) holds the sleep timer and the wait-for-song-end flag, while the controller stops at song end; `DisplayMetadata` (`display_metadata.dart`) loads the current song's lyric, chorus and quality list and drops late results, and the controller re-exposes them as getters.
- MV (`lib/ui/mv_page.dart`, detail from `rust/src/qq/mv.rs`) has its own media_kit `Player` + `VideoController` that opens the stream URL directly, outside `PlayerController` and the audio cache relay; opening it pauses `PlayerController`.

### Audio sources and caching

- `AudioSource.resolve` (`lib/player/audio_source.dart`) tries a downloaded file first, then the local cache, then an online URL, then any cached quality when offline.
- Online audio never reaches media_kit directly. `rust/src/qq/audio_cache.rs` runs a local relay that streams to the player while it writes the whole file to the cache, and evicts least-recently-played songs above the size limit (`pref:audio_cache_limit_mb`, default 1024 MB). Encrypted formats are decrypted in that relay (`qmc.rs` for QMCv2 ekeys, `encrypted_audio.rs` for format detection and header checks), so the player and the cache only ever see plain audio.
- `rust/src/qq/quality.rs` builds the list of quality tiers for the current account. Special formats (DTS, 360 Reality Audio, NAC) depend on optional platform decoders (`dts.rs`, `ra360.rs`, `nac.rs`), which exist only on Windows x86_64 and Android aarch64; on other targets `available()` returns false. Their C++ sources live in `native/` and are built by `windows/CMakeLists.txt` and `android/app/build.gradle.kts` (via `native/android/CMakeLists.txt`), not by cargo.

### Lyrics

- `api.getLyric` returns a parsed `Lyric` (lines with per-word timing), so Dart never parses lyric text. Downloaded local songs read the embedded or sibling lyrics (`download::local_lyric`); online ones come from `music::lyric`, which decrypts the `crypt:1` QRC payload with QQ's modified 3DES (`qrc.rs`; standard DES won't work), and `lyric.rs` parses LRC/QRC and aligns translation and romanization lines to the original by time.
- `PlayerController` holds the current `lyric` and `lyricIndexAt`; the in-app view (`lib/ui/player_lyrics.dart`) and the lyrics windows (`LyricsFeed`) both read from it.

### Downloads

- `rust/src/qq/download/` owns the queue, retries, concurrency and Wi-Fi-only rules. Download records live in the DB; `lib/download/download_controller.dart` keeps a copy that updates from `watchDownloads` events. It uses the same URL lookup with quality fallback and the same in-flight decryption as playback, then saves a tagged plain file (lyrics embedded or as a sibling `.lrc`).
- Each file carries a `kanade:<id>:<quality>` comment tag. After a reinstall, `restore_downloads` uses it to match files in the download folder back to songs. Untagged files are imported as local songs (`download::is_local`).
- On Android, Rust calls Kotlin over JNI (`MediaStoreBridge.kt`) to write into MediaStore `Music/Kanade` (records keep `content://` URIs), to watch metered network, and to drive `DownloadService`'s foreground notification.

### UI

- `lib/ui/home_shell.dart` is the app shell (bottom nav when narrow, drawn and animated by `mobile_chrome.dart` with its state owned by the shell; on wide windows the sidebar from `desktop_sidebar.dart` and the bar from `desktop_player_bar.dart`). The player is a custom route (`player_route.dart`, `player_page.dart`) that animates out of the mini player / bar.
- Glass effects come from the patched `third_party/liquid_glass_widgets`, wrapped by `lib/ui/glass.dart` (`KanadeGlass`). Use the `liquid-glass-widgets` skill when editing glass UI.
- Shared list/state helpers to reuse: `Pager` (`lib/ui/pager.dart`, paged loading that survives tab switches and keeps its entrance stagger) and `state_illustration.dart` (empty/error illustrations, `ErrorState` with retry animation).
- `ExcludeSemantics(excluding: Platform.isWindows)` in `main.dart` deliberately works around a Flutter Windows accessibility crash. Keep it.
- Widgets come from the split `material_ui` / `cupertino_ui` packages, not `package:flutter/material.dart`; don't mix the two. For the same reason the app uses `lib/l10n/localizations_delegates.dart` instead of the gen-l10n `AppLocalizations.localizationsDelegates`, which would make widgets fall back to English.
- The ARB template is `lib/l10n/app_zh.arb` (Chinese is the source language). Code comments and docs are mostly in Chinese.

### Windows desktop integration

- Tray, close-to-tray, global hotkeys and start-at-login live in `lib/desktop/` (`DesktopIntegration`, `DesktopSettings`) and talk to `windows/runner/desktop_integration.cpp` over the `kanade/desktop` MethodChannel. The native side forwards close clicks, tray menu and hotkeys; Dart pushes tray tooltip and menu text.
- Other runner pieces: `taskbar_thumbnail.cpp` (taskbar hover preview with cover and prev/play/next, `kanade/taskbar`, Dart side `lib/player/taskbar_thumbnail.dart`) and `software_rendering.cpp` (`kanade/rendering`; a registry flag read at startup in `main.cpp` that hooks the engine's `GetProcAddress` so ANGLE gets a WARP device).

### Lyrics window (Windows desktop lyrics / Android floating lyrics)

- One `LyricsWindowSettings` (`lib/settings/lyrics_window_settings.dart`) drives both. `LyricsFeed` (`lib/player/lyrics_feed.dart`) pushes lyrics and position to the native window, which advances the position on its own; Dart only resyncs when play state changes or the position jumps.
- Windows: `DesktopIntegration` owns the feed over `kanade/desktop`; the window is `windows/runner/desktop_lyrics.cpp` (layered topmost Direct2D/DirectWrite window). Dart's `LyricsAlign` order must match the native `Align` enum.
- Android: `FloatingLyrics` (attached in `_MediaSessionHost`) talks to `FloatingLyrics.kt` over `kanade/lyrics`; the native side reports overlay changes (lock, size, drag, close) back through `applyLyricsState`.

### Song recognition

- `lib/recognition/recognition_controller.dart` records PCM from the microphone or from device output (Windows: WASAPI loopback in `rust/src/device_audio.rs`; Android: playback capture over the `kanade/recognize/pcm` EventChannel) and calls `api.recognizeSong` (`rust/src/qq/recognize.rs`). On Android, `android_recognition_platform.dart` drives a floating bubble and foreground service (`RecognizeBubble.kt`, `RecognizeService.kt`) over the `kanade/recognize` MethodChannel.

### Login

- `rust/src/qq/login.rs` handles QR login. The QQ Music app-authorization flow waits for the scan result over a minimal MQTT 5 client carried on WebSocket (`mqtt.rs`), which implements only the packets that flow needs.

### App updates

- `rust/src/update.rs` reads a version manifest from the repo's `update-manifest` branch (`stable.json` / `preview.json`), downloads the installer from GitHub Releases and verifies its SHA-256. With the mirror pref on, it fetches both through `ghfast.top` / `gh-proxy.com` instead of GitHub; mirrors don't forward the GitHub API, so version info is a plain file. Each manifest has a `<channel>.json.sig` Ed25519 signature that the release workflow makes with the `UPDATE_SIGNING_KEY` secret; `update.rs` verifies it against the built-in `MANIFEST_KEY` before trusting the hashes, so a mirror cannot swap the installer.
- The release workflow writes that manifest, so changing the manifest shape means changing `release.yml` and `update.rs` together. Dart-side prefs and install live in `lib/update/app_update.dart`.
- Release notes come from `release-notes/<tag>.md` when it exists, otherwise from the commit log.

### Patched dependencies (`third_party/`)

- `audio_service`: notification artwork cache capped at 4 MB.
- `smtc_windows`: bindings regenerated with frb 2.13.0 to match the project.
- `liquid_glass_widgets` (1.27.0): arc lens plus Windows background refraction; `GlassIconButton` defaults to the native press inflation and sheen instead of a fixed squash. Every `package:flutter/cupertino.dart` import is swapped for `cupertino_ui`, including in files new from upstream. Version bumps are a 3-way `git merge-file <vendored> <old-clean> <new-clean>` per changed file against clean pub.dev archives, then `flutter analyze` to catch stray imports.

## Reference material

- `docs/qqmusic-api.md` maps each upstream QQ Music HTTP/MQTT endpoint to its Rust/Dart entry point. Read it before adding or changing an API call.
- `captures/` holds local `.har` / `.saz` / `.etl` / `.pcapng` captures (gitignored). Use them as reference for request shapes; they contain credentials, so never commit or quote them.
- Frame/perf/screenshot integration tests run with `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/<name>_test.dart` (add `--profile` for perf). Each test's header comment has its exact command and device. Driving on the Android phone replaces the installed release build and wipes its data, so ask first.
- `rust/tests/live.rs` holds opt-in live smoke tests. They read the login state from the HAR at `QQMUSIC_TEST_HAR` into an in-memory DB.
- Releases are built by `.github/workflows/release.yml` when a `v*` tag is pushed (Flutter 3.50.2, Windows zip + Inno Setup installer, Android arm64 APK).
