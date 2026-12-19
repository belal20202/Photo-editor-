// خوارزميات معالجة الصور (Dart نقي) — تعمل داخل Isolate حتى لا تجمّد الواجهة.
// جميع الصور بصيغة RGBA (4 بايت لكل بكسل).

import 'dart:math' as math;
import 'dart:typed_data';

int _c8(num v) => v < 0 ? 0 : (v > 255 ? 255 : v.round());

Uint8List _dilate(Uint8List m, int w, int h, int r) {
  final t = Uint8List(w * h);
  final o = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final x0 = x - r < 0 ? 0 : x - r;
      final x1 = x + r > w - 1 ? w - 1 : x + r;
      var v = 0;
      for (var k = x0; k <= x1; k++) {
        if (m[row + k] != 0) {
          v = 1;
          break;
        }
      }
      t[row + x] = v;
    }
  }
  for (var y = 0; y < h; y++) {
    final y0 = y - r < 0 ? 0 : y - r;
    final y1 = y + r > h - 1 ? h - 1 : y + r;
    for (var x = 0; x < w; x++) {
      var v = 0;
      for (var k = y0; k <= y1; k++) {
        if (t[k * w + x] != 0) {
          v = 1;
          break;
        }
      }
      o[y * w + x] = v;
    }
  }
  return o;
}

/// تمويه صندوقي (RGB فقط) بعدة مرات لتقريب التمويه الغاوسي.
Uint8List _boxBlur(Uint8List src, int w, int h, int r, int passes) {
  final a = Uint8List.fromList(src);
  final b = Uint8List(src.length);
  final d = 2 * r + 1;
  for (var p = 0; p < passes; p++) {
    for (var y = 0; y < h; y++) {
      for (var c = 0; c < 3; c++) {
        var sum = 0;
        for (var k = -r; k <= r; k++) {
          final xx = k < 0 ? 0 : (k > w - 1 ? w - 1 : k);
          sum += a[(y * w + xx) * 4 + c];
        }
        for (var x = 0; x < w; x++) {
          b[(y * w + x) * 4 + c] = sum ~/ d;
          final xa = x + r + 1 > w - 1 ? w - 1 : x + r + 1;
          final xr = x - r < 0 ? 0 : x - r;
          sum += a[(y * w + xa) * 4 + c] - a[(y * w + xr) * 4 + c];
        }
      }
    }
    for (var x = 0; x < w; x++) {
      for (var c = 0; c < 3; c++) {
        var sum = 0;
        for (var k = -r; k <= r; k++) {
          final yy = k < 0 ? 0 : (k > h - 1 ? h - 1 : k);
          sum += b[(yy * w + x) * 4 + c];
        }
        for (var y = 0; y < h; y++) {
          a[(y * w + x) * 4 + c] = sum ~/ d;
          final ya = y + r + 1 > h - 1 ? h - 1 : y + r + 1;
          final yr = y - r < 0 ? 0 : y - r;
          sum += b[(ya * w + x) * 4 + c] - b[(yr * w + x) * 4 + c];
        }
      }
    }
  }
  return a;
}

// ───────────────────────── حذف العناصر (Inpainting) ─────────────────────────
// ترميم بالرقع (Criminisi): تُملأ المنطقة المحذوفة بنسخ رقع مشابهة من محيطها
// مع إكمال الخطوط، ثم تُمزج الحواف وتُضاف حبيبات تطابق حبيبات الصورة.

Uint8List inpaintRgba(Uint8List rgba, int w, int h, Uint8List mask) {
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      if (mask[row + x] > 127) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return rgba;
  final out = Uint8List.fromList(rgba);

  final bw = maxX - minX + 1, bh = maxY - minY + 1;
  final margin = math.max(24, (math.max(bw, bh) * 0.6).round());
  final rx0 = math.max(0, minX - margin - 4);
  final ry0 = math.max(0, minY - margin - 4);
  final rx1 = math.min(w - 1, maxX + margin + 4);
  final ry1 = math.min(h - 1, maxY + margin + 4);
  final rw = rx1 - rx0 + 1, rh = ry1 - ry0 + 1;

  // منطقة الحذف على دقة الصورة (مع توسيع 3 بكسل لتغطية الحواف والظلال الخفيفة)
  var hole = Uint8List(rw * rh);
  for (var y = 0; y < rh; y++) {
    for (var x = 0; x < rw; x++) {
      hole[y * rw + x] = mask[(ry0 + y) * w + rx0 + x] > 127 ? 1 : 0;
    }
  }
  hole = _dilate(hole, rw, rh, 3);

  // تصغير منطقة العمل إن كانت كبيرة (السرعة)
  final s = math.min(1.0, 320 / math.max(rw, rh));
  final sw = math.max(16, (rw * s).round());
  final sh = math.max(16, (rh * s).round());
  final scx = rw / sw, scy = rh / sh;

  final col = Uint8List(sw * sh * 3);
  final known = Uint8List(sw * sh);
  for (var sy = 0; sy < sh; sy++) {
    for (var sx = 0; sx < sw; sx++) {
      final fx = ((sx + 0.5) * scx - 0.5).clamp(0.0, rw - 1.0).toDouble();
      final fy = ((sy + 0.5) * scy - 0.5).clamp(0.0, rh - 1.0).toDouble();
      final x0 = fx.floor(), y0 = fy.floor();
      final x1 = math.min(rw - 1, x0 + 1), y1 = math.min(rh - 1, y0 + 1);
      final tx = fx - x0, ty = fy - y0;
      final i00 = ((ry0 + y0) * w + rx0 + x0) * 4;
      final i10 = ((ry0 + y0) * w + rx0 + x1) * 4;
      final i01 = ((ry0 + y1) * w + rx0 + x0) * 4;
      final i11 = ((ry0 + y1) * w + rx0 + x1) * 4;
      final di = (sy * sw + sx) * 3;
      for (var c = 0; c < 3; c++) {
        final v = (out[i00 + c] * (1 - tx) + out[i10 + c] * tx) * (1 - ty) +
            (out[i01 + c] * (1 - tx) + out[i11 + c] * tx) * ty;
        col[di + c] = v.round();
      }
      final bx0 = (sx * scx).floor().clamp(0, rw - 1).toInt();
      final bxm = ((sx + 0.5) * scx).floor().clamp(0, rw - 1).toInt();
      final bx1 = (((sx + 1) * scx).ceil() - 1).clamp(0, rw - 1).toInt();
      final by0 = (sy * scy).floor().clamp(0, rh - 1).toInt();
      final bym = ((sy + 0.5) * scy).floor().clamp(0, rh - 1).toInt();
      final by1 = (((sy + 1) * scy).ceil() - 1).clamp(0, rh - 1).toInt();
      var isHole = false;
      for (final yy in <int>[by0, bym, by1]) {
        for (final xx in <int>[bx0, bxm, bx1]) {
          if (hole[yy * rw + xx] == 1) isHole = true;
        }
      }
      known[sy * sw + sx] = isHole ? 0 : 1;
    }
  }
  if (s < 1.0) {
    final inv = Uint8List(sw * sh);
    for (var i = 0; i < sw * sh; i++) {
      inv[i] = known[i] == 0 ? 1 : 0;
    }
    final d = _dilate(inv, sw, sh, 1);
    for (var i = 0; i < sw * sh; i++) {
      known[i] = d[i] == 1 ? 0 : 1;
    }
  }

  const ph = 4;
  const side = 2 * ph + 1;
  final src = Uint8List.fromList(known);
  final integ = Int32List((sw + 1) * (sh + 1));
  for (var y = 0; y < sh; y++) {
    var rowSum = 0;
    for (var x = 0; x < sw; x++) {
      rowSum += src[y * sw + x];
      integ[(y + 1) * (sw + 1) + x + 1] = integ[y * (sw + 1) + x + 1] + rowSum;
    }
  }
  bool fullySrc(int cx, int cy) {
    final x0 = cx - ph, y0 = cy - ph;
    final sum = integ[(y0 + side) * (sw + 1) + x0 + side] -
        integ[y0 * (sw + 1) + x0 + side] -
        integ[(y0 + side) * (sw + 1) + x0] +
        integ[y0 * (sw + 1) + x0];
    return sum == side * side;
  }

  double gray(int i) =>
      0.299 * col[i * 3] + 0.587 * col[i * 3 + 1] + 0.114 * col[i * 3 + 2];

  double dataTerm(int x, int y) {
    final self = known[y * sw + x].toDouble();
    double kv(int xx, int yy) =>
        (xx < 0 || yy < 0 || xx >= sw || yy >= sh) ? self : known[yy * sw + xx].toDouble();
    var nx = kv(x + 1, y) - kv(x - 1, y);
    var ny = kv(x, y + 1) - kv(x, y - 1);
    final nl = math.sqrt(nx * nx + ny * ny);
    if (nl < 1e-6) return 0;
    nx /= nl;
    ny /= nl;
    var bestMag = 0.0, gx = 0.0, gy = 0.0;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final qx = x + dx, qy = y + dy;
        if (qx < 1 || qy < 1 || qx > sw - 2 || qy > sh - 2) continue;
        final qi = qy * sw + qx;
        if (known[qi] == 0 ||
            known[qi - 1] == 0 ||
            known[qi + 1] == 0 ||
            known[qi - sw] == 0 ||
            known[qi + sw] == 0) {
          continue;
        }
        final ggx = (gray(qi + 1) - gray(qi - 1)) / 2;
        final ggy = (gray(qi + sw) - gray(qi - sw)) / 2;
        final mag = ggx * ggx + ggy * ggy;
        if (mag > bestMag) {
          bestMag = mag;
          gx = ggx;
          gy = ggy;
        }
      }
    }
    if (bestMag == 0) return 0;
    return (-gy * nx + gx * ny).abs() / 255.0;
  }

  double ssd(int cx, int cy, int tx, int ty, double limit) {
    var sum = 0.0;
    for (var dy = -ph; dy <= ph; dy++) {
      final yy = ty + dy;
      if (yy < 0 || yy >= sh) continue;
      for (var dx = -ph; dx <= ph; dx++) {
        final xx = tx + dx;
        if (xx < 0 || xx >= sw) continue;
        final ti = yy * sw + xx;
        if (known[ti] == 0) continue;
        final si = (cy + dy) * sw + (cx + dx);
        final d0 = col[ti * 3] - col[si * 3];
        final d1 = col[ti * 3 + 1] - col[si * 3 + 1];
        final d2 = col[ti * 3 + 2] - col[si * 3 + 2];
        sum += d0 * d0 + d1 * d1 + d2 * d2;
      }
      if (sum >= limit) return sum;
    }
    return sum;
  }

  final conf = Float32List(sw * sh);
  var unknown = 0;
  for (var i = 0; i < sw * sh; i++) {
    if (known[i] == 1) {
      conf[i] = 1;
    } else {
      unknown++;
    }
  }
  final rnd = math.Random(7);
  final spanX = sw - 2 * ph, spanY = sh - 2 * ph;
  var prevTx = -1, prevTy = -1, prevCx = -1, prevCy = -1;

  while (unknown > 0) {
    var bestP = -1.0, bestC = 0.0;
    var tx = -1, ty = -1;
    for (var y = 0; y < sh; y++) {
      for (var x = 0; x < sw; x++) {
        final idx = y * sw + x;
        if (known[idx] == 1) continue;
        final front = (x > 0 && known[idx - 1] == 1) ||
            (x < sw - 1 && known[idx + 1] == 1) ||
            (y > 0 && known[idx - sw] == 1) ||
            (y < sh - 1 && known[idx + sw] == 1);
        if (!front) continue;
        var cs = 0.0;
        var n = 0;
        final y0 = math.max(0, y - ph), y1 = math.min(sh - 1, y + ph);
        final x0 = math.max(0, x - ph), x1 = math.min(sw - 1, x + ph);
        for (var yy = y0; yy <= y1; yy++) {
          for (var xx = x0; xx <= x1; xx++) {
            cs += conf[yy * sw + xx];
            n++;
          }
        }
        final c = cs / n;
        final p = c * (0.1 + math.min(1.0, dataTerm(x, y) * 2));
        if (p > bestP) {
          bestP = p;
          bestC = c;
          tx = x;
          ty = y;
        }
      }
    }
    if (tx < 0) break;

    var bestS = double.infinity;
    var cx = -1, cy = -1;
    for (var k = 0; k < 1200; k++) {
      int sx2, sy2;
      if (k < 600) {
        sx2 = ph + rnd.nextInt(spanX);
        sy2 = ph + rnd.nextInt(spanY);
      } else {
        sx2 = tx + rnd.nextInt(121) - 60;
        sy2 = ty + rnd.nextInt(121) - 60;
        if (sx2 < ph || sy2 < ph || sx2 >= sw - ph || sy2 >= sh - ph) continue;
      }
      if (!fullySrc(sx2, sy2)) continue;
      final v = ssd(sx2, sy2, tx, ty, bestS);
      if (v < bestS) {
        bestS = v;
        cx = sx2;
        cy = sy2;
      }
    }
    if (prevCx >= 0) {
      final sx2 = prevCx + (tx - prevTx), sy2 = prevCy + (ty - prevTy);
      if (sx2 >= ph && sy2 >= ph && sx2 < sw - ph && sy2 < sh - ph && fullySrc(sx2, sy2)) {
        final v = ssd(sx2, sy2, tx, ty, bestS);
        if (v < bestS) {
          bestS = v;
          cx = sx2;
          cy = sy2;
        }
      }
    }

    if (cx < 0) {
      // لا توجد رقعة مناسبة: املأ البكسل بمتوسط جيرانه المعروفين
      final idx = ty * sw + tx;
      var r = 0, g = 0, b = 0, n = 0;
      void add(int i) {
        if (known[i] == 1) {
          r += col[i * 3];
          g += col[i * 3 + 1];
          b += col[i * 3 + 2];
          n++;
        }
      }

      if (tx > 0) add(idx - 1);
      if (tx < sw - 1) add(idx + 1);
      if (ty > 0) add(idx - sw);
      if (ty < sh - 1) add(idx + sw);
      if (n > 0) {
        col[idx * 3] = r ~/ n;
        col[idx * 3 + 1] = g ~/ n;
        col[idx * 3 + 2] = b ~/ n;
      }
      known[idx] = 1;
      conf[idx] = bestC;
      unknown--;
      continue;
    }

    for (var dy = -ph; dy <= ph; dy++) {
      final yy = ty + dy;
      if (yy < 0 || yy >= sh) continue;
      for (var dx = -ph; dx <= ph; dx++) {
        final xx = tx + dx;
        if (xx < 0 || xx >= sw) continue;
        final ti = yy * sw + xx;
        if (known[ti] == 1) continue;
        final si = (cy + dy) * sw + (cx + dx);
        col[ti * 3] = col[si * 3];
        col[ti * 3 + 1] = col[si * 3 + 1];
        col[ti * 3 + 2] = col[si * 3 + 2];
        known[ti] = 1;
        conf[ti] = bestC;
        unknown--;
      }
    }
    prevTx = tx;
    prevTy = ty;
    prevCx = cx;
    prevCy = cy;
  }

  // تقدير حبيبات الصورة الأصلية (لإخفاء النعومة عند التصغير)
  var sigma = 0.0;
  if (s < 1.0 && rw > 4 && rh > 4) {
    var sumSq = 0.0;
    var cnt = 0;
    for (var k = 0; k < 4000; k++) {
      final x = 1 + rnd.nextInt(rw - 2), y = 1 + rnd.nextInt(rh - 2);
      if (hole[y * rw + x] == 1) continue;
      double luma(int xx, int yy) {
        final i = ((ry0 + yy) * w + rx0 + xx) * 4;
        return 0.299 * out[i] + 0.587 * out[i + 1] + 0.114 * out[i + 2];
      }

      final d = luma(x, y) - (luma(x - 1, y) + luma(x + 1, y) + luma(x, y - 1) + luma(x, y + 1)) / 4;
      sumSq += d * d;
      cnt++;
    }
    if (cnt > 0) sigma = math.sqrt(sumSq / cnt / 1.25);
  }

  final hole2 = _dilate(hole, rw, rh, 2);
  final base = Uint8List.fromList(out);
  for (var y = 0; y < rh; y++) {
    for (var x = 0; x < rw; x++) {
      final idx = y * rw + x;
      final a = hole[idx] == 1 ? 1.0 : (hole2[idx] == 1 ? 0.5 : 0.0);
      if (a == 0) continue;
      final fx = ((x + 0.5) / scx - 0.5).clamp(0.0, sw - 1.0).toDouble();
      final fy = ((y + 0.5) / scy - 0.5).clamp(0.0, sh - 1.0).toDouble();
      final x0 = fx.floor(), y0 = fy.floor();
      final x1 = math.min(sw - 1, x0 + 1), y1 = math.min(sh - 1, y0 + 1);
      final tx = fx - x0, ty = fy - y0;
      final noise = (hole[idx] == 1 && sigma > 0)
          ? (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 2 * sigma
          : 0.0;
      final oi = ((ry0 + y) * w + rx0 + x) * 4;
      for (var c = 0; c < 3; c++) {
        final v = (col[(y0 * sw + x0) * 3 + c] * (1 - tx) + col[(y0 * sw + x1) * 3 + c] * tx) * (1 - ty) +
            (col[(y1 * sw + x0) * 3 + c] * (1 - tx) + col[(y1 * sw + x1) * 3 + c] * tx) * ty +
            noise;
        out[oi + c] = _c8(base[oi + c] * (1 - a) + v * a);
      }
    }
  }
  return out;
}

// ───────────────────────── التجميل (تبييض/تنعيم/تمويه) ─────────────────────────

double _ramp(double v, double lo, double hi, double soft) {
  final a = ((v - lo) / soft).clamp(0.0, 1.0).toDouble();
  final b = ((hi - v) / soft).clamp(0.0, 1.0).toDouble();
  return a * b;
}

/// وزن لون البشرة (0..1) اعتماداً على YCbCr
double _skin(int r, int g, int b) {
  final y = 0.299 * r + 0.587 * g + 0.114 * b;
  final cb = 128 - 0.168736 * r - 0.331264 * g + 0.5 * b;
  final cr = 128 + 0.5 * r - 0.418688 * g - 0.081312 * b;
  return _ramp(cb, 77, 127, 8) * _ramp(cr, 133, 173, 8) * (y < 35 ? y / 35 : 1.0);
}

/// mode: 0 تبييض البشرة، 1 تنعيم البشرة، 2 تبييض الأسنان، 3 تمويه
Uint8List retouchRgba(
  Uint8List rgba,
  int w,
  int h,
  Uint8List mask,
  int mode,
  double amount,
  bool skinOnly,
) {
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (mask[y * w + x] > 2) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return rgba;
  final out = Uint8List.fromList(rgba);
  final maxSide = math.max(w, h);

  var rad = 0;
  if (mode == 1) rad = math.max(2, (maxSide * 0.003 * (1 + amount * 3)).round());
  if (mode == 3) rad = math.max(4, (maxSide * 0.012 * (0.4 + amount * 2)).round());

  Uint8List? blurred;
  var rx0 = 0, ry0 = 0, rw = 0;
  if (rad > 0) {
    rx0 = math.max(0, minX - rad - 2);
    ry0 = math.max(0, minY - rad - 2);
    final rx1 = math.min(w - 1, maxX + rad + 2);
    final ry1 = math.min(h - 1, maxY + rad + 2);
    rw = rx1 - rx0 + 1;
    final rh = ry1 - ry0 + 1;
    final region = Uint8List(rw * rh * 4);
    for (var y = 0; y < rh; y++) {
      region.setRange(y * rw * 4, (y + 1) * rw * 4, rgba, ((ry0 + y) * w + rx0) * 4);
    }
    blurred = _boxBlur(region, rw, rh, rad, 3);
  }

  for (var y = minY; y <= maxY; y++) {
    for (var x = minX; x <= maxX; x++) {
      final m = mask[y * w + x];
      if (m < 3) continue;
      final a = m / 255.0;
      final i = (y * w + x) * 4;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final luma = 0.299 * r + 0.587 * g + 0.114 * b;
      double nr = r.toDouble(), ng = g.toDouble(), nb = b.toDouble();

      if (mode == 0) {
        var k = a * amount;
        if (skinOnly) k *= _skin(r, g, b);
        final lift = k * 0.45, mix = k * 0.2;
        nr = r + (255 - r) * lift;
        ng = g + (255 - g) * lift;
        nb = b + (255 - b) * lift;
        nr = nr * (1 - mix) + luma * mix;
        ng = ng * (1 - mix) + luma * mix;
        nb = nb * (1 - mix) + luma * mix;
      } else if (mode == 2) {
        final wt = ((luma - 70) / 40).clamp(0.0, 1.0).toDouble();
        final k = a * amount * wt;
        final mix = k * 0.7, lift = k * 0.3;
        nr = r * (1 - mix) + luma * mix;
        ng = g * (1 - mix) + luma * mix;
        nb = b * (1 - mix) + luma * mix;
        nr += (255 - nr) * lift;
        ng += (255 - ng) * lift;
        nb += (255 - nb) * lift;
      } else if (blurred != null) {
        final bi = (((y - ry0) * rw) + (x - rx0)) * 4;
        var k = mode == 1 ? a * amount * 0.9 : a;
        if (mode == 1 && skinOnly) k *= _skin(r, g, b);
        nr = r * (1 - k) + blurred[bi] * k;
        ng = g * (1 - k) + blurred[bi + 1] * k;
        nb = b * (1 - k) + blurred[bi + 2] * k;
      }
      out[i] = _c8(nr);
      out[i + 1] = _c8(ng);
      out[i + 2] = _c8(nb);
    }
  }
  return out;
}

// ───────────────────────── حدة وتحسين تلقائي ─────────────────────────

Uint8List sharpenRgba(Uint8List rgba, int w, int h, double amount) {
  final blur = _boxBlur(rgba, w, h, 2, 1);
  final out = Uint8List.fromList(rgba);
  final n = w * h;
  for (var p = 0; p < n; p++) {
    final i = p * 4;
    for (var c = 0; c < 3; c++) {
      out[i + c] = _c8(rgba[i + c] + amount * (rgba[i + c] - blur[i + c]));
    }
  }
  return out;
}

Uint8List autoEnhanceRgba(Uint8List rgba, int w, int h) {
  final hist = List<int>.filled(256, 0);
  final n = w * h;
  for (var p = 0; p < n; p++) {
    final i = p * 4;
    hist[(0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2]).round()]++;
  }
  final cut = (n * 0.005).round();
  var lo = 0, hi = 255, acc = 0;
  for (var v = 0; v < 256; v++) {
    acc += hist[v];
    if (acc > cut) {
      lo = v;
      break;
    }
  }
  acc = 0;
  for (var v = 255; v >= 0; v--) {
    acc += hist[v];
    if (acc > cut) {
      hi = v;
      break;
    }
  }
  if (hi - lo < 10) return rgba;
  final scale = 255.0 / (hi - lo);
  final out = Uint8List.fromList(rgba);
  for (var p = 0; p < n; p++) {
    final i = p * 4;
    final r = (rgba[i] - lo) * scale;
    final g = (rgba[i + 1] - lo) * scale;
    final b = (rgba[i + 2] - lo) * scale;
    final l = 0.299 * r + 0.587 * g + 0.114 * b;
    out[i] = _c8(l + (r - l) * 1.1);
    out[i + 1] = _c8(l + (g - l) * 1.1);
    out[i + 2] = _c8(l + (b - l) * 1.1);
  }
  return out;
}
