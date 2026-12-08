import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
  test(
    'Blink masks meet at solid black and reveal the center before the edges',
    () async {
      const size = Size(160, 160);
      final frame = await paintPixels(size, (canvas) {
        canvas.drawColor(const Color(0xff3fb950), BlendMode.src);
        const BlinkLids(.38, 108).paint(canvas, size);
      });
      final closed = await paintPixels(size, (canvas) {
        canvas.drawColor(const Color(0xff3fb950), BlendMode.src);
        const BlinkLids(0, 108).paint(canvas, size);
      });
      int pixel(ByteData data, int x, int y) =>
          data.getUint32(4 * (y * 160 + x));
      expect(pixel(frame, 80, 80), 0x3fb950ff);
      expect(pixel(frame, 80, 42), 0x000000ff);
      expect(pixel(frame, 80, 118), 0x000000ff);
      expect(
        {
          for (var index = 0; index < closed.lengthInBytes; index += 4)
            closed.getUint32(index),
        },
        {0x000000ff},
      );
    },
  );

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
