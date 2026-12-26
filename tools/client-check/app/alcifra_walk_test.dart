// The weekly client check's emulator walk (core #2142, item 3): the official PeerTube app, built as its debug variant and
// driven on an Android emulator through its own screens: the server is added as a person adds it, the seeded clip is
// opened, and playback is watched to advance. Copied into the app's integration_test/ directory at its newest release
// tag and run there with `flutter test … -d <emulator>`, so the widgets, the strings and the player are the app's own,
// never a copy kept here.
//
// The app speaks TLS to the host it is given; the run installed the check edge's authority into the emulator's system
// trust store first (emulator/trust-edge.sh), which the app's HTTP client and the platform's player both read. Every wait
// here polls in real time: the binding runs live, the network is real, and nothing settles on its own while a list
// shimmers. A wait that runs out names where the walk stood and what the screen said, so a red run reads without a
// screenshot.
// The app's widgets come from the material_ui package since release v3.0.2; importing Flutter's own material.dart
// here would make find.byType(TextFormField) (and every other widget type) match none of the app's widgets.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:peertube/features/platform/platform.dart';
import 'package:peertube/features/video/player/video_player_providers.dart';
import 'package:peertube/features/video/video_list/video_miniature.dart';
import 'package:peertube/l10n/app_localizations.dart';
import 'package:peertube/main.dart' as app;
import 'package:peertube/routes/explore/add_platform_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:peertube/routes/video/adaptive_video_screen.dart';
import 'package:peertube/routes/video/video_screen.dart';
import 'package:video_player/video_player.dart';

/// The video host, as a person types it. A define, because the device sees none of the runner's environment.
const String host = String.fromEnvironment('ALCIFRA_CHECK_HOST', defaultValue: 'tube.test');

/// The seeded clip's name (seed.sh).
const String clip = String.fromEnvironment('ALCIFRA_CHECK_CLIP', defaultValue: 'Test pattern');

const Duration step = Duration(milliseconds: 500);
const Duration network = Duration(seconds: 90);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the app adds the server, opens the clip, and playback advances', (tester) async {
    await app.main();
    await tester.pump(const Duration(seconds: 3));
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    // Onboarding: the second button goes straight to the platform list.
    await tap(tester, find.text(l10n.iKnowWhereToGo), 'the onboarding screen');

    // The platform list: its toolbar's + opens the add screen; the host goes in as typed, Connect asks the server.
    await tap(tester, iconLabelled(l10n.addAPlatform), 'the platform list');
    await waitFor(tester, find.byType(AddPlatformScreen), 'the add-platform screen');
    await tester.enterText(find.byType(TextFormField), host);
    await tester.pump(step);
    await tap(tester, find.text(l10n.connect), 'the add-platform screen');

    // The app reads the version and the config, announces the switch (confirmed here), lands on the host's home, and
    // offers a login once (closed here: the walk browses as a guest). Then the clip is in the list.
    final confirm = find.descendant(of: find.byType(PlatformDialog), matching: find.text(l10n.confirm));
    final closeLogin = find.descendant(of: find.byType(AlertDialog), matching: iconLabelled(l10n.cancel));
    // The wait below covers the platform SWITCH as well as the listing, and a red run of it used to say only that the
    // clip never showed (#21): not whether the switch dialog came up, stood there, or an error dialog took its place.
    // The situation is named every five seconds and in the timeout itself.
    var waited = 0;
    var lastConnectTap = 0;
    await waitFor(tester, find.text(clip), 'the platform home with the seeded clip', timeout: network,
        diagnose: () => situation(tester), meanwhile: () async {
      await tapIfPresent(tester, confirm);
      await tapIfPresent(tester, closeLogin);
      waited++;
      // A Connect press that never landed otherwise reads as a 90 s stall (#30): while the add screen is up with NO
      // dialog and the field holds the host, press Connect again every ~10 s. The screen ignores the press while it
      // is loading, and a press that DID land shows a dialog, which stops this.
      if (find.byType(AddPlatformScreen).evaluate().isNotEmpty &&
          find.byType(PlatformDialog).evaluate().isEmpty &&
          find.byType(AlertDialog).evaluate().isEmpty &&
          waited - lastConnectTap >= 20) {
        lastConnectTap = waited;
        await tapIfPresent(tester, find.text(l10n.connect));
      }
      if (waited % 10 == 0) {
        debugPrint('walk: still waiting for the clip after ${waited * step.inMilliseconds ~/ 1000} s; ${situation(tester)}');
      }
    });
    // The clip is listed twice (a horizontal shelf and the main list); the first match may sit under a header and take
    // no tap. The tile around the last one is scrolled into view and its own gesture target tapped; a tap that opens no
    // video screen within a while is tried once more on the other listing.
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first), listen: false);
    // Opened: the app's player controller exists for the clip (the video route's widget type is the app's own business).
    bool opened() => container.read(myVideoPlayerControllerProvider) != null || find.byType(VideoScreen).evaluate().isNotEmpty;
    Future<bool> openedWithin(Duration span) async => await pollOrNull<bool>(tester, timeout: span, () => opened() ? true : null) ?? false;
    for (final text in [find.text(clip).last, find.text(clip).first]) {
      final tile = find.ancestor(of: text, matching: find.byType(VideoMiniature)).first;
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(seconds: 1));
      final target = find.descendant(of: tile, matching: find.byType(GestureDetector)).first;
      // A pointer tap first, as a person taps; on an emulator the list may still be settling and swallow it (runs 4 and 7
      // of this check), so the tile's own tap handler is then invoked as the pointer would have: the app's path, not ours.
      await tester.tap(target, warnIfMissed: false);
      await tester.pump(step);
      var how = 'a pointer tap';
      if (!await openedWithin(const Duration(seconds: 15))) {
        tester.widget<GestureDetector>(target).onTap?.call();
        await tester.pump(step);
        how = 'the tile\'s tap handler';
      }
      final isOpen = await openedWithin(const Duration(seconds: 15));
      debugPrint('walk: tapped the clip; opened by $how: $isOpen');
      if (isOpen) {
        break;
      }
    }

    // Playback, read from the app's own controller through its provider: the position must move while it plays.
    final controller = await poll<VideoPlayerController>(tester, 'an initialised player for the clip', timeout: network, () {
      final current = container.read(myVideoPlayerControllerProvider);
      return current != null && current.value.isInitialized ? current : null;
    }, progress: () {
      final current = container.read(myVideoPlayerControllerProvider);
      debugPrint('walk: video screens ${find.byType(VideoScreen).evaluate().length}, controller ${current == null ? 'none' : current.value}');
    });
    expect(controller.value.hasError, isFalse, reason: controller.value.errorDescription);
    final player = container.read(myVideoPlayerControllerProvider.notifier);
    if (controller.value.position > const Duration(seconds: 5)) {
      await player.seekTo(Duration.zero, notifyWatching: false);
    }
    if (!controller.value.isPlaying) {
      await player.play();
    }
    final before = controller.value.position;
    await tester.pump(const Duration(seconds: 5));
    final after = controller.value.position;
    debugPrint('walk: position $before → $after, playing ${controller.value.isPlaying}, duration ${controller.value.duration}');
    expect(controller.value.hasError, isFalse, reason: controller.value.errorDescription);
    expect(after - before, greaterThanOrEqualTo(const Duration(seconds: 2)), reason: 'playback did not advance');

    // The walk is proven. What follows is the app being torn down under a test harness it was not written for: its
    // providers are disposed while their screens' post-frame callbacks still run, which Riverpod reports as
    // UnmountedRefException. Playback is stopped first and the player's screen left, then those teardown reports are
    // logged rather than counted, so a green walk is not called red by the harness. Anything else still fails the test.
    await player.pause();
    try {
      // The app draws its own back control, so the route is left through its router; a failure to leave is no finding.
      GoRouter.of(tester.element(find.byType(AdaptiveVideoScreen).first)).pop();
    } catch (error) {
      debugPrint('walk: could not leave the player screen: $error');
    }
    await tester.pump(const Duration(seconds: 2));
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exception.runtimeType.toString() == 'UnmountedRefException') {
        debugPrint('walk: the app reported a disposed provider while being torn down (ignored): ${details.exception}');
        return;
      }
      previousOnError?.call(details);
    };
  });
}

/// An icon the app labels for assistive technology (its toolbar buttons carry no text).
Finder iconLabelled(String label) =>
    find.byWidgetPredicate((widget) => widget is Icon && widget.semanticLabel == label, description: 'an icon labelled "$label"');

/// Pumps until [finder] matches, running [meanwhile] between pumps for the dialogs that may stand in the way.
Future<Finder> waitFor(
  WidgetTester tester,
  Finder finder,
  String where, {
  Duration timeout = const Duration(seconds: 30),
  Future<void> Function()? meanwhile,
  String Function()? diagnose,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(step);
    if (finder.evaluate().isNotEmpty) return finder;
    if (meanwhile != null) await meanwhile();
  }
  final extra = diagnose == null ? '' : '; the walk stood in: ${diagnose()}';
  fail('$where did not show $finder within ${timeout.inSeconds} s; the screen says: ${visibleTexts()}$extra');
}

Future<void> tap(WidgetTester tester, Finder finder, String where, {Duration timeout = const Duration(seconds: 30)}) async {
  final found = await waitFor(tester, finder, where, timeout: timeout);
  await tester.tap(found.first);
  await tester.pump(step);
}

Future<void> tapIfPresent(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) return;
  await tester.tap(finder.first);
  await tester.pump(step);
}

/// Pumps until [read] answers, for state the widgets do not show as text; [progress] is told every ten seconds.
Future<T> poll<T>(WidgetTester tester, String what, T? Function() read, {Duration timeout = const Duration(seconds: 30), void Function()? progress}) async =>
    await pollOrNull(tester, read, timeout: timeout, progress: progress)
        ?? fail('$what did not appear within ${timeout.inSeconds} s; the screen says: ${visibleTexts()}');

Future<T?> pollOrNull<T>(WidgetTester tester, T? Function() read, {Duration timeout = const Duration(seconds: 30), void Function()? progress}) async {
  final deadline = DateTime.now().add(timeout);
  var ticks = 0;
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(step);
    final value = read();
    if (value != null) return value;
    if (++ticks % 20 == 0) progress?.call();
  }
  return null;
}

/// What the platform-switch side of the walk holds right now: the dialogs on screen (with their texts) and what the
/// add screen's field carries. A wait for the clip times out after 90 s, and the screen's texts alone could not say
/// whether the switch dialog never came up, stood there unconfirmed, or an error dialog had replaced it (#21).
String situation(WidgetTester tester) {
  final parts = <String>[];
  if (find.byType(PlatformDialog).evaluate().isNotEmpty) {
    parts.add('the platform-switch dialog is up');
  }

  // The ADD SCREEN's own texts (#30): its inline error message is not a dialog, so a refusal there used to read as
  // "the field holds "tube.test"" and nothing else. Everything the screen shows — label, hint, error — is named.
  if (find.byType(AddPlatformScreen).evaluate().isNotEmpty) {
    final texts = find
        .descendant(of: find.byType(AddPlatformScreen), matching: find.byType(Text))
        .evaluate()
        .map((text) => (text.widget as Text).data)
        .whereType<String>()
        .map((text) => text.trim())
        .where((text) => text.isNotEmpty)
        .join(' / ');
    parts.add('the add screen says: $texts');
  }

  for (final element in find.byType(Dialog).evaluate()) {
    final texts = find
        .descendant(of: find.byWidget(element.widget), matching: find.byType(Text))
        .evaluate()
        .map((text) => (text.widget as Text).data)
        .whereType<String>()
        .map((text) => text.trim())
        .where((text) => text.isNotEmpty)
        .join(' / ');
    parts.add('a dialog says: $texts');
  }

  final fields = find.byType(TextField);
  if (fields.evaluate().isNotEmpty) {
    parts.add('the field holds "${tester.widget<TextField>(fields.first).controller?.text ?? ''}"');
  }

  return parts.isEmpty ? 'no dialog and no field' : parts.join('; ');
}

/// What a person would read on the screen now: the context a failed wait reports.
String visibleTexts() => find
    .byType(Text)
    .evaluate()
    .map((element) => (element.widget as Text).data)
    .whereType<String>()
    .map((text) => text.trim())
    .where((text) => text.isNotEmpty)
    .take(40)
    .join(' | ');
