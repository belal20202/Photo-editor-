import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'algorithms.dart';

/// الصورة العاملة: بكسلات RGBA كاملة (حتى 4096 بكسل للضلع الأطول).
class Work {
  final Uint8List rgba;
  final int w;
  final int h;
  const Work(this.rgba, this.w, this.h);
}

/// ضربة فرشاة بإحداثيات نسبية (0..1) ونصف قطر نسبي لعرض الصورة.
class BrushStroke {
  final List<ui.Offset> pts;
  final double radius;
  BrushStroke(this.pts, this.radius);
}

const int maxWorkSide = 4096;

Future<ui.Image> imageFromRgba(Uint8List rgba, int w, int h, {int? targetWidth}) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(
    buf,
    width: w,
    height: h,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec(targetWidth: targetWidth);
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buf.dispose();
  return frame.image;
}

/// فك ترميز الصورة (مع تصغيرها أثناء الفك إن كانت أكبر من 4096).
Future<Work> decodeToWork(Uint8List bytes) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buf);
  final ow = desc.width, oh = desc.height;
  int? tw, th;
  if (math.max(ow, oh) > maxWorkSide) {
    if (ow >= oh) {
      tw = maxWorkSide;
    } else {
      th = maxWorkSide;
    }
  }
  final codec = await desc.instantiateCodec(targetWidth: tw, targetHeight: th);
  final frame = await codec.getNextFrame();
  codec.dispose();
  desc.dispose();
  buf.dispose();
  final im = frame.image;
  final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  final work = Work(bd!.buffer.asUint8List(), im.width, im.height);
  im.dispose();
  return work;
}

Future<Uint8List> rasterizeMask(
  List<BrushStroke> strokes,
  int w,
  int h, {
  double blurSigma = 0,
}) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  for (final s in strokes) {
    final p = ui.Paint()
      ..color = const ui.Color(0xFFFFFFFF)
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = s.radius * 2 * w;
    if (blurSigma > 0) p.maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, blurSigma);
    if (s.pts.length == 1) {
      final q = s.pts.first;
      p.style = ui.PaintingStyle.fill;
      c.drawCircle(ui.Offset(q.dx * w, q.dy * h), s.radius * w, p);
    } else {
      final path = ui.Path()..moveTo(s.pts.first.dx * w, s.pts.first.dy * h);
      for (var i = 1; i < s.pts.length; i++) {
        path.lineTo(s.pts[i].dx * w, s.pts[i].dy * h);
      }
      c.drawPath(path, p);
    }
  }
  final pic = rec.endRecording();
  final im = await pic.toImage(w, h);
  final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
  im.dispose();
  pic.dispose();
  final px = bd!.buffer.asUint8List();
  final m = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    m[i] = px[i * 4];
  }
  return m;
}

Future<Work> _render(
  Work wk,
  int outW,
  int outH,
  void Function(ui.Canvas c, ui.Image src) draw,
) async {
  final src = await imageFromRgba(wk.rgba, wk.w, wk.h);
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  draw(c, src);
  final pic = rec.endRecording();
  final out = await pic.toImage(outW, outH);
  final bd = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  src.dispose();
  pic.dispose();
  out.dispose();
  return Work(bd!.buffer.asUint8List(), outW, outH);
}

/// تدوير (بمضاعفات 90°) وقلب أفقي — يُطبَّق القلب أولاً ثم التدوير.
Future<Work> transformWork(Work wk, {int turns = 0, bool flip = false}) {
  final t = ((turns % 4) + 4) % 4;
  final odd = t % 2 != 0;
  final ow = odd ? wk.h : wk.w;
  final oh = odd ? wk.w : wk.h;
  return _render(wk, ow, oh, (c, src) {
    c.translate(ow / 2, oh / 2);
    c.rotate(t * math.pi / 2);
    if (flip) c.scale(-1, 1);
    c.translate(-wk.w / 2, -wk.h / 2);
    c.drawImage(src, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.high);
  });
}

/// قص مركزي بنسبة عرض/ارتفاع محددة.
Future<Work> cropAspect(Work wk, double ratio) {
  var cw = wk.w.toDouble();
  var ch = cw / ratio;
  if (ch > wk.h) {
    ch = wk.h.toDouble();
    cw = ch * ratio;
  }
  final ow = cw.round(), oh = ch.round();
  final x = (wk.w - ow) / 2, y = (wk.h - oh) / 2;
  return _render(wk, ow, oh, (c, src) {
    c.drawImageRect(
      src,
      ui.Rect.fromLTWH(x, y, ow.toDouble(), oh.toDouble()),
      ui.Rect.fromLTWH(0, 0, ow.toDouble(), oh.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
  });
}

// أغلفة Isolate (دوال عليا حتى لا تلتقط كائنات الواجهة)
Future<Uint8List> runInpaint(Uint8List rgba, int w, int h, Uint8List mask) =>
    Isolate.run(() => inpaintRgba(rgba, w, h, mask));

Future<Uint8List> runRetouch(
  Uint8List rgba,
  int w,
  int h,
  Uint8List mask,
  int mode,
  double amount,
  bool skinOnly,
) =>
    Isolate.run(() => retouchRgba(rgba, w, h, mask, mode, amount, skinOnly));

Future<Uint8List> runSharpen(Uint8List rgba, int w, int h, double amount) =>
    Isolate.run(() => sharpenRgba(rgba, w, h, amount));

Future<Uint8List> runEnhance(Uint8List rgba, int w, int h) =>
    Isolate.run(() => autoEnhanceRgba(rgba, w, h));
