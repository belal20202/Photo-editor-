import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;

import 'overlays.dart';

enum ExportFormat { png, jpg }

const MethodChannel _channel = MethodChannel('photo_studio/saver');

Uint8List _encodeJpg(Map<String, dynamic> a) {
  final im = img.Image.fromBytes(
    width: a['w'] as int,
    height: a['h'] as int,
    bytes: (a['bytes'] as Uint8List).buffer,
    numChannels: 4,
  );
  return Uint8List.fromList(img.encodeJpg(im, quality: 100));
}

/// يرسم الصورة بالفلتر + التظليل + النصوص بدقة الصورة العاملة ويحفظها في التحميلات.
Future<String> exportToDownloads({
  required ui.Image source,
  required List<double> matrix,
  required List<TextOverlay> overlays,
  required double vignette,
  required ExportFormat format,
}) async {
  for (final o in overlays) {
    safeFont(o.font);
  }
  await GoogleFonts.pendingFonts();

  final w = source.width, h = source.height;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.drawImage(
    source,
    ui.Offset.zero,
    ui.Paint()
      ..colorFilter = ui.ColorFilter.matrix(matrix)
      ..filterQuality = ui.FilterQuality.high,
  );
  paintOverlays(canvas, ui.Size(w.toDouble(), h.toDouble()), overlays, vignette: vignette);
  final pic = rec.endRecording();
  final out = await pic.toImage(w, h);
  pic.dispose();

  late Uint8List data;
  late String ext;
  late String mime;
  if (format == ExportFormat.png) {
    final bd = await out.toByteData(format: ui.ImageByteFormat.png);
    data = bd!.buffer.asUint8List();
    ext = 'png';
    mime = 'image/png';
  } else {
    final bd = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
    data = await compute(_encodeJpg, <String, dynamic>{
      'w': w,
      'h': h,
      'bytes': bd!.buffer.asUint8List(),
    });
    ext = 'jpg';
    mime = 'image/jpeg';
  }
  out.dispose();

  final name = 'PhotoStudio_${DateTime.now().millisecondsSinceEpoch}.$ext';
  final path = await _channel.invokeMethod<String>('saveToDownloads', {
    'bytes': data,
    'name': name,
    'mime': mime,
  });
  return path ?? 'Download/$name';
}
