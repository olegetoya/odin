import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path_provider/path_provider.dart';

import '../core/persistence/database.dart';
import 'obsidian.dart';

Future<void> _identityUpdate = Future.value();

Future<void> updatePlatformIdentity(
  OdinAppearance appearance,
  Environment environment,
) {
  _identityUpdate = _identityUpdate.then((_) async {
    try {
      if (Platform.isAndroid) {
        final variant = appearance.palette.isLight ? 'Light' : 'Dark';
        final name = appearance.isCustom
            ? 'Standard'
            : '${accents.keys.elementAt(appearance.preset)}$variant';
        await const MethodChannel('odin/identity')
            .invokeMethod<void>('setLauncherIcon', name);
      } else if (Platform.isWindows) {
        final channel = const MethodChannel('odin/window');
        await channel.invokeMethod<void>(
          'setAppearance',
          appearance.palette.isLight,
        );
        final directory = await getApplicationSupportDirectory();
        final cache = await Directory(
          '${directory.path}${Platform.pathSeparator}identity',
        ).create(recursive: true);
        final file = File(
          '${cache.path}${Platform.pathSeparator}${environment.name}.ico',
        );
        final logo = await vg.loadPicture(
          SvgStringLoader(
            OrbitLogo.tinted(
              await OrbitLogo.loaded,
              appearance.externalAccent,
              appearance.palette,
            ),
          ),
          null,
        );
        try {
          await file.writeAsBytes(await _icon(logo), flush: true);
        } finally {
          logo.picture.dispose();
        }
        await channel.invokeMethod<void>('setIcon', file.path);
      }
    } on MissingPluginException {
      // Widget tests and hosts without identity integration still use the Flutter theme.
    } on PlatformException catch (error) {
      debugPrint('ODIN platform appearance: ${error.code}');
    } on FileSystemException {
      debugPrint('ODIN could not write its window icon.');
    } on StateError {
      debugPrint('ODIN could not render its window icon.');
    }
  });
  return _identityUpdate;
}

Future<Uint8List> _icon(PictureInfo logo) async {
  const sizes = [16, 24, 32, 48, 64, 128, 256];
  final images = <ByteData>[];
  for (final size in sizes) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(size / logo.size.width, size / logo.size.height)
      ..drawPicture(logo.picture);
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(size, size);
      try {
        images.add((await image.toByteData(format: ui.ImageByteFormat.png))!);
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
  final header = ByteData(6 + 16 * sizes.length)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, sizes.length, Endian.little);
  var offset = header.lengthInBytes;
  for (final (index, size) in sizes.indexed) {
    final entry = 6 + 16 * index;
    final length = images[index].lengthInBytes;
    header
      ..setUint8(entry, size == 256 ? 0 : size)
      ..setUint8(entry + 1, size == 256 ? 0 : size)
      ..setUint16(entry + 4, 1, Endian.little)
      ..setUint16(entry + 6, 32, Endian.little)
      ..setUint32(entry + 8, length, Endian.little)
      ..setUint32(entry + 12, offset, Endian.little);
    offset += length;
  }
  final icon = BytesBuilder(copy: false)..add(header.buffer.asUint8List());
  for (final image in images) {
    icon.add(
      image.buffer.asUint8List(image.offsetInBytes, image.lengthInBytes),
    );
  }
  return icon.takeBytes();
}
