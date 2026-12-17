import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:odin/app/appearance_preferences.dart';
import 'package:odin/app/odin_blink.dart';
import 'package:odin/features/trackers/streak_display.dart';

Future<ByteData> paintPixels(Size size, void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  final bytes = (await image.toByteData())!;
  image.dispose();
  picture.dispose();
  return bytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<PictureInfo> logoFor(OdinAppearance appearance) async {
    final svg = await rootBundle.loadString('assets/odin-splash.svg');
    final logo = await vg.loadPicture(
      SvgStringLoader(svg.replaceAll('#3fb950', colorHex(appearance.accent))),
      null,
    );
    addTearDown(logo.picture.dispose);
    return logo;
  }

  Widget splash(
    PictureInfo logo,
    OdinAppearance appearance, {
    required bool ready,
    bool reduceMotion = false,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      fit: StackFit.expand,
      children: [
        const Center(child: Text('Workspace')),
        OdinBlink(
          logo: logo,
          ready: ready,
          appearance: appearance,
          reduceMotion: reduceMotion,
        ),
      ],
    ),
  );

  const lightBlue = OdinAppearance(palette: OdinPalette.light, preset: 1);
  final painter = find.descendant(
    of: find.byType(OdinBlink),
    matching: find.byType(CustomPaint),
  );

  for (final (platform, appearance) in [
    (TargetPlatform.android, lightBlue),
    (TargetPlatform.windows, const OdinAppearance(preset: 2)),
  ]) {
    testWidgets('Splash uses the original logo and blinks once over 300 ms', (
      tester,
    ) async {
      final logo = (await tester.runAsync(() => logoFor(appearance)))!;
      final background = appearance.palette.background;
      const size = Size.square(432);
      final splashBackground = find.descendant(
        of: find.byType(OdinBlink),
        matching: find.byType(ColoredBox),
      );

      Future<ByteData> frame() async {
        expect(tester.widget<ColoredBox>(splashBackground).color, background);
        final paint = tester.widget<CustomPaint>(painter).painter!;
        return (await tester.runAsync(
          () => paintPixels(size, (canvas) {
            canvas.drawColor(background, BlendMode.src);
            paint.paint(canvas, size);
          }),
        ))!;
      }

      List<int> bytes(ByteData data) => data.buffer.asUint8List();
      final original = (await tester.runAsync(
        () => paintPixels(size, (canvas) {
          canvas.drawColor(background, BlendMode.src);
          canvas.scale(
            size.width / logo.size.width,
            size.height / logo.size.height,
          );
          canvas.drawPicture(logo.picture);
        }),
      ))!;
      final pixels = List<int>.generate(
        size.width.toInt() * size.height.toInt(),
        (_) => (background.toARGB32() << 8) & 0xffffffff | 0xff,
      );
      bool blank(ByteData data) {
        for (var i = 0; i < pixels.length; i++) {
          if (data.getUint32(i * 4) != pixels[i]) return false;
        }
        return true;
      }

      (double, double) extents(ByteData data) {
        final width = size.width.toInt();
        const angle = -43 * math.pi / 180;
        var along = 0.0, across = 0.0;
        for (var i = 0; i < pixels.length; i++) {
          if (data.getUint32(i * 4) == pixels[i]) continue;
          final x = i % width + .5 - size.width / 2;
          final y = i ~/ width + .5 - size.height / 2;
          along = math.max(
            along,
            (x * math.cos(angle) + y * math.sin(angle)).abs(),
          );
          across = math.max(
            across,
            (y * math.cos(angle) - x * math.sin(angle)).abs(),
          );
        }
        return (along, across);
      }

      await tester.pumpWidget(splash(logo, appearance, ready: false));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(painter), const Size.square(108));
      expect(tester.getCenter(painter), tester.getCenter(splashBackground));
      expect(bytes(await frame()), bytes(original));

      await tester.pumpWidget(splash(logo, appearance, ready: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final closing = await frame();
      final centerPixel = (216 * 432 + 216) * 4;
      expect(
        closing.getUint32(centerPixel),
        (appearance.accent.toARGB32() << 8) & 0xffffffff | 0xff,
      );
      expect(bytes(closing), isNot(bytes(original)));

      await tester.pump(const Duration(milliseconds: 34));
      final nearlyClosed = await frame();
      final (wideAlong, wideAcross) = extents(closing);
      final (thinAlong, thinAcross) = extents(nearlyClosed);
      expect(thinAlong, closeTo(wideAlong, 5));
      expect(thinAcross, lessThan(wideAcross / 4));

      for (final step in [1, 50, 49, 1]) {
        await tester.pump(Duration(milliseconds: step));
        expect(blank(await frame()), isTrue);
      }
      await tester.pump(const Duration(milliseconds: 1));
      expect(blank(await frame()), isFalse);
      await tester.pump(const Duration(milliseconds: 123));
      expect(painter, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(splashBackground, findsNothing);
      await tester.pumpWidget(splash(logo, appearance, ready: true));
      await tester.pump(const Duration(seconds: 1));
      expect(splashBackground, findsNothing);
    }, variant: TargetPlatformVariant.only(platform));
  }

  testWidgets('Reduced Motion keeps the static splash only while loading', (
    tester,
  ) async {
    final logo = (await tester.runAsync(() => logoFor(lightBlue)))!;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpWidget(splash(logo, lightBlue, ready: false));
    expect(painter, findsOneWidget);
    await tester.pumpWidget(splash(logo, lightBlue, ready: true));
    expect(painter, findsNothing);

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      splash(logo, lightBlue, ready: false, reduceMotion: true),
    );
    expect(painter, findsOneWidget);
    await tester.pumpWidget(
      splash(logo, lightBlue, ready: true, reduceMotion: true),
    );
    expect(painter, findsNothing);
  });

  test('Flame contour and core change during a pulse and settle to the resting frame', () async {
    const size = Size(40, 48);
    Future<List<int>> flame(
      int streak,
      double phase, {
      bool weekly = false,
    }) async {
      final result = await paintPixels(size, (canvas) {
        StreakFlamePainter(
          color: const Color(0xff599df5),
          streak: streak,
          weekly: weekly,
          motion: AlwaysStoppedAnimation(phase),
        ).paint(canvas, size);
      });
      return result.buffer.asUint8List();
    }

    final rest = await flame(14, 0);
    expect(await flame(14, .45), isNot(equals(rest)));
    expect(await flame(14, 1), rest);
    expect(await flame(1, 1), isNot(equals(rest)));
    expect(await flame(14, 1, weekly: true), isNot(equals(rest)));
    expect(await flame(0, .45), isNot(equals(await flame(0, 1))));
  });
}
