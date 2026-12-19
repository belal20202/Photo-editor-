// 100 فلتر مبنية على مصفوفات الألوان (4x5) — تعمل على المعاينة والتصدير بنفس النتيجة.

List<double> _identity5() => <double>[
      1, 0, 0, 0, 0,
      0, 1, 0, 0, 0,
      0, 0, 1, 0, 0,
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

/// ضرب مصفوفتين 5x5: النتيجة = a × b (تُطبَّق b أولاً ثم a)
List<double> _mul5(List<double> a, List<double> b) {
  final o = List<double>.filled(25, 0);
  for (var i = 0; i < 5; i++) {
    for (var j = 0; j < 5; j++) {
      var s = 0.0;
      for (var k = 0; k < 5; k++) {
        s += a[i * 5 + k] * b[k * 5 + j];
      }
      o[i * 5 + j] = s;
    }
  }
  return o;
}

List<double> _sat5(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final i = 1 - s;
  return <double>[
    lr * i + s, lg * i, lb * i, 0, 0,
    lr * i, lg * i + s, lb * i, 0, 0,
    lr * i, lg * i, lb * i + s, 0, 0,
    0, 0, 0, 1, 0,
    0, 0, 0, 0, 1,
  ];
}

List<double> _contrast5(double c) {
  final t = 128 * (1 - c);
  return <double>[
    c, 0, 0, 0, t,
    0, c, 0, 0, t,
    0, 0, c, 0, t,
    0, 0, 0, 1, 0,
    0, 0, 0, 0, 1,
  ];
}

List<double> _gain5(double r, double g, double b) => <double>[
      r, 0, 0, 0, 0,
      0, g, 0, 0, 0,
      0, 0, b, 0, 0,
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

List<double> _fade5(double f) {
  final k = 1 - f;
  final t = f * 80;
  return <double>[
    k, 0, 0, 0, t,
    0, k, 0, 0, t,
    0, 0, k, 0, t,
    0, 0, 0, 1, 0,
    0, 0, 0, 0, 1,
  ];
}

List<double> _offset5(double r, double g, double b) => <double>[
      1, 0, 0, 0, r,
      0, 1, 0, 0, g,
      0, 0, 1, 0, b,
      0, 0, 0, 1, 0,
      0, 0, 0, 0, 1,
    ];

List<double> _to5(List<double> m20) =>
    <double>[...m20, 0, 0, 0, 0, 1];

const List<double> identity20 = <double>[
  1, 0, 0, 0, 0,
  0, 1, 0, 0, 0,
  0, 0, 1, 0, 0,
  0, 0, 0, 1, 0,
];

/// دمج مصفوفتين: تُطبَّق [first] ثم [second]
List<double> combine20(List<double> second, List<double> first) =>
    _mul5(_to5(second), _to5(first)).sublist(0, 20);

/// مزج الفلتر مع الصورة الأصلية بحسب الشدة (0..1)
List<double> blendWithIdentity(List<double> m, double t) => List<double>.generate(
      20,
      (i) => identity20[i] + (m[i] - identity20[i]) * t,
    );

/// مصفوفة الضبط اليدوي: كل قيمة من -1 إلى 1
List<double> buildAdjust({
  double brightness = 0,
  double contrast = 0,
  double saturation = 0,
  double warmth = 0,
}) {
  var m = _sat5(1 + saturation);
  m = _mul5(_contrast5(1 + contrast * 0.5), m);
  m = _mul5(_gain5(1 + warmth * 0.15, 1, 1 - warmth * 0.15), m);
  final bri = brightness * 0.25 * 255;
  m = _mul5(_offset5(bri, bri, bri), m);
  return m.sublist(0, 20);
}

class FilterSpec {
  final String ar;
  final String en;
  final double s; // تشبع
  final double c; // تباين
  final double b; // سطوع
  final double r, g, bl; // تضخيم القنوات
  final double f; // بهتان
  final double ro, go, bo; // إزاحة القنوات

  FilterSpec(
    this.ar,
    this.en, {
    this.s = 1,
    this.c = 1,
    this.b = 0,
    this.r = 1,
    this.g = 1,
    this.bl = 1,
    this.f = 0,
    this.ro = 0,
    this.go = 0,
    this.bo = 0,
  });

  List<double> matrix20() {
    var m = _sat5(s);
    m = _mul5(_contrast5(c), m);
    m = _mul5(_gain5(r, g, bl), m);
    if (f > 0) m = _mul5(_fade5(f), m);
    m = _mul5(_offset5(b * 255 + ro, b * 255 + go, b * 255 + bo), m);
    return m.sublist(0, 20);
  }
}

class FilterCategory {
  final String ar;
  final List<FilterSpec> filters;
  int start = 0;
  FilterCategory(this.ar, this.filters);
}

List<FilterCategory> _build() {
  final cats = <FilterCategory>[
    FilterCategory('أساسي', [
      FilterSpec('أصلي', 'Original'),
      FilterSpec('وضوح', 'Clarity', c: 1.15, s: 1.1),
      FilterSpec('ناعم', 'Soft', c: 0.9, b: 0.03, s: 0.95),
      FilterSpec('مشرق', 'Bright', b: 0.1, c: 1.05),
      FilterSpec('داكن', 'Dark', b: -0.1, c: 1.1),
      FilterSpec('تباين عالٍ', 'High Contrast', c: 1.4),
      FilterSpec('تباين منخفض', 'Low Contrast', c: 0.75),
      FilterSpec('مشبع', 'Saturated', s: 1.5),
      FilterSpec('هادئ', 'Muted', s: 0.65),
      FilterSpec('نقي', 'Pure', c: 1.1, b: 0.04, s: 1.1),
    ]),
    FilterCategory('أبيض وأسود', [
      FilterSpec('رمادي', 'Gray', s: 0),
      FilterSpec('رمادي حاد', 'Sharp Gray', s: 0, c: 1.4),
      FilterSpec('رمادي ناعم', 'Soft Gray', s: 0, c: 0.85, b: 0.05),
      FilterSpec('نوار', 'Noir', s: 0, c: 1.5, b: -0.08),
      FilterSpec('فضي', 'Silver', s: 0, b: 0.1, c: 1.1, bl: 1.04),
      FilterSpec('فحمي', 'Charcoal', s: 0, c: 1.25, b: -0.12),
      FilterSpec('ضبابي', 'Misty', s: 0, f: 0.2, c: 0.9),
      FilterSpec('رمادي دافئ', 'Warm Gray', s: 0, r: 1.08, bl: 0.9),
      FilterSpec('رمادي بارد', 'Cool Gray', s: 0, r: 0.92, bl: 1.08),
      FilterSpec('فيلم قديم', 'BW Film', s: 0, c: 1.2, f: 0.12, b: -0.02),
    ]),
    FilterCategory('دافئ', [
      FilterSpec('دفء خفيف', 'Warm Light', s: 1.05, r: 1.06, bl: 0.94),
      FilterSpec('دفء متوسط', 'Warm', r: 1.12, g: 1.02, bl: 0.88),
      FilterSpec('دفء قوي', 'Warm Strong', r: 1.2, g: 1.04, bl: 0.78),
      FilterSpec('غروب', 'Sunset', s: 1.2, r: 1.2, g: 0.98, bl: 0.8, c: 1.05),
      FilterSpec('ذهبي', 'Golden', s: 1.1, r: 1.15, g: 1.08, bl: 0.78, b: 0.03),
      FilterSpec('عسلي', 'Honey', s: 1.1, r: 1.12, g: 1.05, bl: 0.75, f: 0.05),
      FilterSpec('نحاسي', 'Copper', r: 1.2, g: 0.95, bl: 0.8, c: 1.1),
      FilterSpec('شروق', 'Sunrise', s: 1.1, r: 1.15, bl: 0.9, b: 0.05),
      FilterSpec('صيف', 'Summer', s: 1.25, r: 1.1, g: 1.05, bl: 0.9, c: 1.05),
      FilterSpec('خريف', 'Autumn', s: 1.1, r: 1.18, bl: 0.75, c: 1.1),
    ]),
    FilterCategory('بارد', [
      FilterSpec('برودة خفيفة', 'Cool Light', r: 0.95, bl: 1.06),
      FilterSpec('برودة متوسطة', 'Cool', r: 0.9, bl: 1.12),
      FilterSpec('برودة قوية', 'Cool Strong', r: 0.82, g: 0.98, bl: 1.22),
      FilterSpec('جليدي', 'Ice', s: 0.9, r: 0.88, bl: 1.2, b: 0.04),
      FilterSpec('محيط', 'Ocean', s: 1.15, r: 0.85, g: 1.02, bl: 1.18),
      FilterSpec('قمر', 'Moon', s: 0.6, r: 0.9, bl: 1.2, b: -0.03),
      FilterSpec('شتاء', 'Winter', s: 0.85, r: 0.9, g: 0.98, bl: 1.15, c: 1.05),
      FilterSpec('سماء', 'Sky', s: 1.1, r: 0.92, g: 1.02, bl: 1.12, b: 0.03),
      FilterSpec('نعناع', 'Mint', s: 1.05, r: 0.9, g: 1.1, bl: 1.05),
      FilterSpec('فجر', 'Dawn', s: 0.95, r: 0.95, g: 0.98, bl: 1.15, f: 0.08),
    ]),
    FilterCategory('كلاسيكي', [
      FilterSpec('عتيق', 'Vintage', s: 0.8, r: 1.1, bl: 0.8, f: 0.1, c: 0.95),
      FilterSpec('سيبيا', 'Sepia', s: 0, r: 1.2, bl: 0.75, c: 1.05),
      FilterSpec('صورة قديمة', 'Old Photo', s: 0.5, r: 1.12, g: 1.02, bl: 0.78, f: 0.15),
      FilterSpec('بولارويد', 'Polaroid', s: 1.1, r: 1.08, g: 1.02, bl: 0.9, f: 0.12, c: 0.95, b: 0.03),
      FilterSpec('ذكريات', 'Memories', s: 0.9, r: 1.08, bl: 0.88, f: 0.08),
      FilterSpec('السبعينات', '70s', s: 1.1, r: 1.15, bl: 0.8, f: 0.1, c: 1.05),
      FilterSpec('الثمانينات', '80s', s: 1.3, r: 1.05, g: 0.95, bl: 1.1, c: 1.1),
      FilterSpec('كوداك', 'Kodak', s: 1.15, r: 1.1, g: 1.03, bl: 0.88, c: 1.1),
      FilterSpec('فوجي', 'Fuji', s: 1.1, r: 0.97, g: 1.08, bl: 1.02, c: 1.08),
      FilterSpec('ورق قديم', 'Parchment', s: 0.4, r: 1.15, g: 1.05, bl: 0.8, f: 0.12),
    ]),
    FilterCategory('باهت', [
      FilterSpec('باهت خفيف', 'Fade Light', f: 0.08),
      FilterSpec('باهت', 'Fade', f: 0.15, s: 0.9),
      FilterSpec('باهت قوي', 'Fade Strong', f: 0.25, s: 0.8, c: 0.95),
      FilterSpec('ضباب', 'Haze', f: 0.2, c: 0.85, b: 0.04),
      FilterSpec('حلم', 'Dreamy', f: 0.15, s: 0.9, b: 0.06, r: 1.03, bl: 1.03),
      FilterSpec('باستيل', 'Pastel', s: 0.7, f: 0.12, b: 0.08, c: 0.9),
      FilterSpec('غبار', 'Dust', f: 0.18, s: 0.7, r: 1.05, bl: 0.95),
      FilterSpec('مات', 'Matte', f: 0.2, c: 1.1, s: 0.9),
      FilterSpec('رماد', 'Ash', f: 0.22, s: 0.5),
      FilterSpec('ندى', 'Dew', f: 0.1, s: 0.85, b: 0.05, g: 1.03, bl: 1.04),
    ]),
    FilterCategory('سينمائي', [
      FilterSpec('سينما', 'Cinema', c: 1.2, s: 0.9, r: 1.06, bl: 0.94),
      FilterSpec('تيل وبرتقالي', 'Teal Orange', c: 1.15, s: 1.15, r: 1.12, bl: 0.92, bo: 6),
      FilterSpec('ملحمي', 'Epic', c: 1.3, s: 1.1, b: -0.04, r: 1.05),
      FilterSpec('ليلي', 'Night', c: 1.2, s: 0.8, b: -0.12, r: 0.9, bl: 1.15),
      FilterSpec('غموض', 'Mystery', c: 1.25, s: 0.7, b: -0.1, r: 0.95, g: 0.98, bl: 1.08),
      FilterSpec('رعب', 'Horror', c: 1.35, s: 0.5, b: -0.12, r: 1.05, g: 0.95, bl: 0.92),
      FilterSpec('خيال علمي', 'Sci-Fi', c: 1.2, s: 0.9, r: 0.88, g: 1.02, bl: 1.15),
      FilterSpec('ويسترن', 'Western', c: 1.15, s: 0.85, r: 1.18, g: 1.02, bl: 0.78),
      FilterSpec('رومانسي', 'Romantic', c: 0.95, r: 1.1, g: 0.98, b: 0.04, f: 0.06),
      FilterSpec('مظهر الفيلم', 'Film Look', c: 1.1, s: 0.95, f: 0.08, r: 1.04, bl: 0.96),
    ]),
    FilterCategory('حيوي', [
      FilterSpec('حيوية', 'Vivid', s: 1.4, c: 1.1),
      FilterSpec('نابض', 'Pop', s: 1.6, c: 1.15),
      FilterSpec('زاهي', 'Vibrant', s: 1.5, b: 0.03),
      FilterSpec('فائق التشبع', 'Ultra', s: 1.9, c: 1.1),
      FilterSpec('كرنفال', 'Carnival', s: 1.7, c: 1.2, r: 1.05),
      FilterSpec('طبيعة', 'Nature', s: 1.35, g: 1.08, r: 0.97, c: 1.08),
      FilterSpec('ربيع', 'Spring', s: 1.3, g: 1.06, r: 1.02, b: 0.05),
      FilterSpec('استوائي', 'Tropical', s: 1.5, r: 1.03, g: 1.05, bl: 1.03, c: 1.1),
      FilterSpec('نيون', 'Neon', s: 1.8, c: 1.25, b: -0.04),
      FilterSpec('قوس قزح', 'Rainbow', s: 1.6, c: 1.05, b: 0.04),
    ]),
    FilterCategory('ألوان', [
      FilterSpec('وردي', 'Pink', s: 1.05, r: 1.15, g: 0.92, bl: 1.05),
      FilterSpec('أرجواني', 'Purple', s: 1.0, r: 1.05, g: 0.88, bl: 1.2),
      FilterSpec('بنفسجي', 'Violet', s: 1.0, r: 0.98, g: 0.9, bl: 1.25),
      FilterSpec('أزرق', 'Blue', s: 0.95, r: 0.85, g: 0.95, bl: 1.3),
      FilterSpec('تركوازي', 'Turquoise', s: 1.0, r: 0.8, g: 1.1, bl: 1.15),
      FilterSpec('أخضر', 'Green', s: 0.95, r: 0.88, g: 1.2, bl: 0.9),
      FilterSpec('ليموني', 'Lime', s: 1.0, r: 1.0, g: 1.2, bl: 0.75),
      FilterSpec('أصفر', 'Yellow', s: 0.95, r: 1.15, g: 1.15, bl: 0.7),
      FilterSpec('برتقالي', 'Orange', s: 1.0, r: 1.25, g: 1.0, bl: 0.75),
      FilterSpec('أحمر', 'Red', s: 0.95, r: 1.3, g: 0.88, bl: 0.85),
    ]),
    FilterCategory('درامي', [
      FilterSpec('دراما', 'Drama', c: 1.35, s: 1.1, b: -0.05),
      FilterSpec('داكن درامي', 'Dark Drama', c: 1.4, s: 0.9, b: -0.12),
      FilterSpec('ظلال', 'Shadows', c: 1.3, b: -0.15, s: 0.95),
      FilterSpec('إضاءة', 'Highlights', c: 1.25, b: 0.08, s: 1.1),
      FilterSpec('HDR', 'HDR', c: 1.3, s: 1.35, b: 0.02),
      FilterSpec('حاد', 'Crisp', c: 1.45, s: 1.2),
      FilterSpec('قاتم', 'Gloomy', c: 1.2, s: 0.6, b: -0.1),
      FilterSpec('عاصفة', 'Storm', c: 1.3, s: 0.65, r: 0.92, bl: 1.1, b: -0.08),
      FilterSpec('معدني', 'Metal', c: 1.3, s: 0.4, r: 0.97, bl: 1.05),
      FilterSpec('ناري', 'Fire', c: 1.3, s: 1.4, r: 1.25, g: 0.95, bl: 0.7, b: -0.04),
    ]),
  ];
  var start = 0;
  for (final c in cats) {
    c.start = start;
    start += c.filters.length;
  }
  return cats;
}

final List<FilterCategory> filterCategories = _build();
final List<FilterSpec> allFilters = [
  for (final c in filterCategories) ...c.filters,
];
