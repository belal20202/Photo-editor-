import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class LangInfo {
  final String code;
  final String name;
  final String hint;
  const LangInfo(this.code, this.name, this.hint);
}

const List<LangInfo> languages = [
  LangInfo('ar', 'العربية', 'اكتب هنا'),
  LangInfo('en', 'English', 'Write here'),
  LangInfo('fr', 'Français', 'Écrivez ici'),
  LangInfo('es', 'Español', 'Escribe aquí'),
  LangInfo('de', 'Deutsch', 'Hier schreiben'),
  LangInfo('tr', 'Türkçe', 'Buraya yazın'),
];

const List<String> _arabicFonts = [
  'Cairo', 'Tajawal', 'Almarai', 'Amiri', 'Amiri Quran', 'Changa', 'El Messiri',
  'Harmattan', 'Lateef', 'Lemonada', 'Mada', 'Markazi Text', 'Reem Kufi',
  'Scheherazade New', 'Aref Ruqaa', 'Katibeh', 'Jomhuria', 'Lalezar',
  'Noto Kufi Arabic', 'Noto Naskh Arabic', 'IBM Plex Sans Arabic', 'Readex Pro',
  'Baloo Bhaijaan 2', 'Kufam', 'Rakkas', 'Mirza', 'Vibes', 'Cairo Play',
  'Alexandria', 'Zain', 'Marhey', 'Rubik', 'Noto Sans Arabic', 'Blaka',
];

// خطوط لاتينية تدعم الحروف الإضافية للفرنسية والإسبانية والألمانية والتركية
const List<String> _latinFonts = [
  'Roboto', 'Open Sans', 'Lato', 'Montserrat', 'Poppins', 'Oswald', 'Raleway',
  'Playfair Display', 'Merriweather', 'Nunito', 'Ubuntu', 'PT Sans',
  'Source Sans 3', 'Work Sans', 'Quicksand', 'Rubik', 'Josefin Sans', 'Fira Sans',
  'Lobster', 'Pacifico', 'Dancing Script', 'Caveat', 'Abril Fatface', 'Anton',
  'Righteous', 'Comfortaa', 'Cinzel', 'Great Vibes', 'Amatic SC', 'Archivo Black',
  'Bangers', 'Fredoka', 'Baloo 2', 'Kanit', 'Teko', 'Inter', 'DM Sans', 'Lora',
  'EB Garamond', 'Cormorant Garamond', 'Libre Baskerville', 'Alfa Slab One',
  'Courgette', 'Sacramento', 'Staatliches', 'Zilla Slab', 'Space Mono',
];

List<String> fontsFor(String lang) => lang == 'ar' ? _arabicFonts : _latinFonts;

TextStyle safeFont(String family) {
  try {
    return GoogleFonts.getFont(family);
  } catch (_) {
    return const TextStyle();
  }
}

class TextOverlay {
  String text;
  String lang;
  String font;
  double dx, dy; // مركز النص (نسبة من العرض/الارتفاع)
  double size; // حجم الخط كنسبة من عرض الصورة
  double rotation; // بالراديان
  double opacity;
  Color color;
  bool bold, italic, shadow, outline, background;

  TextOverlay({
    required this.text,
    required this.lang,
    required this.font,
    this.dx = 0.5,
    this.dy = 0.5,
    this.size = 0.08,
    this.rotation = 0,
    this.opacity = 1,
    this.color = Colors.white,
    this.bold = false,
    this.italic = false,
    this.shadow = true,
    this.outline = false,
    this.background = false,
  });
}

bool _isRtl(String s) => RegExp(r'[\u0590-\u08FF]').hasMatch(s);

TextPainter _layout(TextOverlay o, double fs, double maxW, {required bool stroke}) {
  final outlineColor = o.color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
  final style = safeFont(o.font).copyWith(
    fontSize: fs,
    fontWeight: o.bold ? FontWeight.bold : FontWeight.normal,
    fontStyle: o.italic ? FontStyle.italic : FontStyle.normal,
    height: 1.25,
    color: stroke ? null : o.color.withValues(alpha: o.opacity),
    foreground: stroke
        ? (Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fs * 0.1
          ..strokeJoin = StrokeJoin.round
          ..color = outlineColor.withValues(alpha: o.opacity))
        : null,
    shadows: (o.shadow && !stroke)
        ? [
            Shadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: fs * 0.12,
              offset: Offset(fs * 0.04, fs * 0.05),
            ),
          ]
        : null,
  );
  return TextPainter(
    text: TextSpan(text: o.text, style: style),
    textDirection: _isRtl(o.text) ? TextDirection.rtl : TextDirection.ltr,
    textAlign: TextAlign.center,
    textWidthBasis: TextWidthBasis.longestLine,
  )..layout(maxWidth: maxW);
}

/// يرسم التظليل الحوفي (Vignette) والنصوص — يُستخدم في المعاينة والتصدير بنفس الكود.
void paintOverlays(
  Canvas canvas,
  Size size,
  List<TextOverlay> list, {
  int selected = -1,
  double vignette = 0,
}) {
  if (vignette > 0) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: (vignette * 0.85).clamp(0.0, 1.0).toDouble()),
          ],
          stops: const [0.5, 1.0],
        ).createShader(rect),
    );
  }
  for (var i = 0; i < list.length; i++) {
    final o = list[i];
    if (o.text.trim().isEmpty) continue;
    final fs = o.size * size.width;
    final fill = _layout(o, fs, size.width * 0.9, stroke: false);
    final TextPainter? outline =
        o.outline ? _layout(o, fs, size.width * 0.9, stroke: true) : null;
    canvas.save();
    canvas.translate(o.dx * size.width, o.dy * size.height);
    canvas.rotate(o.rotation);
    final off = Offset(-fill.width / 2, -fill.height / 2);
    if (o.background) {
      final pad = fs * 0.25;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(off.dx - pad, off.dy - pad * 0.6, fill.width + pad * 2, fill.height + pad * 1.2),
          Radius.circular(fs * 0.25),
        ),
        Paint()..color = Colors.black.withValues(alpha: 0.5 * o.opacity),
      );
    }
    outline?.paint(canvas, off);
    fill.paint(canvas, off);
    if (i == selected) {
      canvas.drawRect(
        (off & Size(fill.width, fill.height)).inflate(6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF00E5FF),
      );
    }
    canvas.restore();
  }
}

class OverlayPainter extends CustomPainter {
  final List<TextOverlay> overlays;
  final int selected;
  final double vignette;
  OverlayPainter(this.overlays, {this.selected = -1, this.vignette = 0});

  @override
  void paint(Canvas canvas, Size size) =>
      paintOverlays(canvas, size, overlays, selected: selected, vignette: vignette);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
