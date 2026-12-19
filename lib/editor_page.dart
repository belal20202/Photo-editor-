import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'exporter.dart';
import 'filters.dart';
import 'imaging.dart';
import 'overlays.dart';

const List<Color> _palette = [
  Colors.white, Colors.black, Color(0xFFFFD60A), Colors.red, Colors.orange,
  Colors.green, Colors.teal, Colors.blue, Colors.indigo, Colors.purple,
  Colors.pink, Colors.brown, Colors.grey, Color(0xFFFFC0CB),
];

const List<String> _beautyModes = ['تبييض البشرة', 'تنعيم البشرة', 'تبييض الأسنان', 'تمويه'];

class EditorPage extends StatefulWidget {
  final Uint8List bytes;
  const EditorPage({super.key, required this.bytes});

  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  Work? _work;
  ui.Image? _img;
  ui.Image? _thumb;
  final List<Work> _undo = [];

  int _tab = 0;

  // فلاتر وضبط
  int _cat = 0;
  int _filter = 0;
  double _intensity = 1;
  double _brightness = 0, _contrast = 0, _saturation = 0, _warmth = 0, _vignette = 0;

  // نصوص
  final List<TextOverlay> _texts = [];
  int _sel = -1;
  String _lang = 'ar';
  final TextEditingController _textCtl = TextEditingController();
  double _baseSize = 0.08, _baseRot = 0;

  // فرشاة (حذف / تجميل)
  final List<BrushStroke> _strokes = [];
  double _brush = 0.04;
  int _bmode = 0;
  double _amount = 0.6;
  bool _skinOnly = true;
  Size _box = Size.zero;

  bool _busy = false;
  String _busyMsg = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _img?.dispose();
    _thumb?.dispose();
    _textCtl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final w = await decodeToWork(widget.bytes);
      await _setWork(w, push: false);
    } catch (e) {
      _snack('تعذر فتح الصورة: $e');
    }
  }

  Future<void> _setWork(Work w, {bool push = true}) async {
    final img = await imageFromRgba(w.rgba, w.w, w.h);
    final th = await imageFromRgba(w.rgba, w.w, w.h, targetWidth: 180);
    if (!mounted) {
      img.dispose();
      th.dispose();
      return;
    }
    final old = _img, oldT = _thumb, prev = _work;
    setState(() {
      if (push && prev != null) {
        _undo.add(prev);
        if (_undo.length > 3) _undo.removeAt(0);
      }
      _work = w;
      _img = img;
      _thumb = th;
      _strokes.clear();
    });
    old?.dispose();
    oldT?.dispose();
  }

  Future<void> _doUndo() async {
    if (_undo.isEmpty || _busy) return;
    final w = _undo.removeLast();
    await _setWork(w, push: false);
  }

  Future<void> _run(String msg, Future<Work> Function() op) async {
    if (_busy || _work == null) return;
    setState(() {
      _busy = true;
      _busyMsg = msg;
    });
    try {
      final w = await op();
      await _setWork(w);
    } catch (e) {
      _snack('تعذر التنفيذ: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 4)));
  }

  List<double> get _matrix {
    final f = blendWithIdentity(allFilters[_filter].matrix20(), _intensity);
    final a = buildAdjust(
      brightness: _brightness,
      contrast: _contrast,
      saturation: _saturation,
      warmth: _warmth,
    );
    return combine20(a, f);
  }

  // ───────────── حفظ ─────────────
  Future<void> _save() async {
    final fmt = await showModalBottomSheet<ExportFormat>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('صيغة الحفظ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            ListTile(
              leading: const Icon(Icons.high_quality_rounded),
              title: const Text('PNG — بدون فقدان للجودة'),
              onTap: () => Navigator.pop(ctx, ExportFormat.png),
            ),
            ListTile(
              leading: const Icon(Icons.image_rounded),
              title: const Text('JPG — جودة 100% وحجم أصغر'),
              onTap: () => Navigator.pop(ctx, ExportFormat.jpg),
            ),
          ],
        ),
      ),
    );
    if (fmt == null || _img == null) return;
    setState(() {
      _busy = true;
      _busyMsg = 'جارٍ المعالجة والحفظ بالدقة الكاملة...';
    });
    try {
      final path = await exportToDownloads(
        source: _img!,
        matrix: _matrix,
        overlays: _texts,
        vignette: _vignette,
        format: fmt,
      );
      _snack('تم الحفظ في: $path');
    } catch (e) {
      _snack('فشل الحفظ: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────── نصوص ─────────────
  void _warmFonts(String font) {
    safeFont(font);
    GoogleFonts.pendingFonts().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _addText() {
    final info = languages.firstWhere((l) => l.code == _lang);
    final o = TextOverlay(text: info.hint, lang: _lang, font: fontsFor(_lang).first);
    setState(() {
      _texts.add(o);
      _sel = _texts.length - 1;
      _textCtl.text = o.text;
    });
    _warmFonts(o.font);
  }

  void _selectText(int i) {
    setState(() {
      _sel = i;
      _lang = _texts[i].lang;
      _textCtl.text = _texts[i].text;
    });
  }

  void _setLang(String code) {
    setState(() {
      _lang = code;
      if (_sel >= 0 && _sel < _texts.length) {
        final o = _texts[_sel];
        o.lang = code;
        o.font = fontsFor(code).first;
        _warmFonts(o.font);
      }
    });
  }

  // ───────────── فرشاة ─────────────
  Offset _norm(Offset p) => Offset(
        (p.dx / _box.width).clamp(0.0, 1.0).toDouble(),
        (p.dy / _box.height).clamp(0.0, 1.0).toDouble(),
      );

  void _applyRemove() {
    final wk = _work;
    if (wk == null || _strokes.isEmpty) {
      _snack('ارسم بإصبعك فوق العنصر المراد حذفه أولاً');
      return;
    }
    final strokes = List<BrushStroke>.of(_strokes);
    _run('جارٍ حذف العنصر وترميم الخلفية...', () async {
      final mask = await rasterizeMask(strokes, wk.w, wk.h);
      final out = await runInpaint(wk.rgba, wk.w, wk.h, mask);
      return Work(out, wk.w, wk.h);
    });
  }

  void _applyRetouch() {
    final wk = _work;
    if (wk == null || _strokes.isEmpty) {
      _snack('ارسم بإصبعك فوق المنطقة المطلوبة أولاً');
      return;
    }
    final strokes = List<BrushStroke>.of(_strokes);
    final mode = _bmode, amount = _amount, skinOnly = _skinOnly;
    _run('جارٍ تطبيق ${_beautyModes[mode]}...', () async {
      final sigma = math.max(1.0, strokes.first.radius * wk.w * 0.3);
      final mask = await rasterizeMask(strokes, wk.w, wk.h, blurSigma: sigma);
      final out = await runRetouch(wk.rgba, wk.w, wk.h, mask, mode, amount, skinOnly);
      return Work(out, wk.w, wk.h);
    });
  }

  // ───────────── واجهة ─────────────
  Widget _canvas() {
    final img = _img;
    if (img == null) return const Center(child: CircularProgressIndicator());
    final brushTab = _tab == 3 || _tab == 4;
    return Center(
      child: AspectRatio(
        aspectRatio: img.width / img.height,
        child: LayoutBuilder(builder: (context, bc) {
          _box = Size(bc.maxWidth, bc.maxHeight);
          final stack = Stack(
            fit: StackFit.expand,
            children: [
              ColorFiltered(
                colorFilter: ColorFilter.matrix(_matrix),
                child: RawImage(image: img, fit: BoxFit.fill),
              ),
              CustomPaint(
                painter: OverlayPainter(
                  _texts,
                  selected: _tab == 2 ? _sel : -1,
                  vignette: _vignette,
                ),
              ),
              if (brushTab)
                CustomPaint(
                  painter: _StrokesPainter(
                    _strokes,
                    _tab == 3 ? const Color(0x88FF1744) : const Color(0x8800E5FF),
                  ),
                ),
            ],
          );
          if (_tab == 2) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onScaleStart: (d) {
                if (_sel < 0 || _sel >= _texts.length) return;
                _baseSize = _texts[_sel].size;
                _baseRot = _texts[_sel].rotation;
              },
              onScaleUpdate: (d) {
                if (_sel < 0 || _sel >= _texts.length) return;
                final o = _texts[_sel];
                setState(() {
                  o.dx += d.focalPointDelta.dx / _box.width;
                  o.dy += d.focalPointDelta.dy / _box.height;
                  if (d.pointerCount > 1) {
                    o.size = (_baseSize * d.scale).clamp(0.02, 0.4).toDouble();
                    o.rotation = _baseRot + d.rotation;
                  }
                });
              },
              child: stack,
            );
          }
          if (brushTab) {
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) =>
                  setState(() => _strokes.add(BrushStroke([_norm(d.localPosition)], _brush))),
              onPanUpdate: (d) {
                if (_strokes.isEmpty) return;
                setState(() => _strokes.last.pts.add(_norm(d.localPosition)));
              },
              child: stack,
            );
          }
          return stack;
        }),
      ),
    );
  }

  Widget _sliderRow(
    String label,
    double value,
    ValueChanged<double> onChanged, {
    double min = -1,
    double max = 1,
    String Function(double)? fmt,
  }) {
    return Row(
      children: [
        const SizedBox(width: 12),
        SizedBox(width: 70, child: Text(label, style: const TextStyle(fontSize: 13))),
        Expanded(child: Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged)),
        SizedBox(
          width: 44,
          child: Text(fmt != null ? fmt(value) : (value * 100).round().toString(),
              style: const TextStyle(fontSize: 12)),
        ),
      ],
    );
  }

  Widget _thumbItem(int idx, FilterSpec f) {
    final sel = idx == _filter;
    final t = _thumb;
    return GestureDetector(
      onTap: () => setState(() => _filter = idx),
      child: Container(
        width: 72,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: sel ? Theme.of(context).colorScheme.primary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: t == null
                    ? const SizedBox()
                    : ColorFiltered(
                        colorFilter: ColorFilter.matrix(f.matrix20()),
                        child: RawImage(image: t, fit: BoxFit.cover, width: 64, height: 64),
                      ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              f.ar,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, fontWeight: sel ? FontWeight.bold : FontWeight.normal),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filtersPanel() {
    final cat = filterCategories[_cat];
    return Column(
      children: [
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: filterCategories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (c, i) => ChoiceChip(
              label: Text(filterCategories[i].ar),
              selected: _cat == i,
              onSelected: (_) => setState(() => _cat = i),
            ),
          ),
        ),
        SizedBox(
          height: 98,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            itemCount: cat.filters.length,
            itemBuilder: (c, i) => _thumbItem(cat.start + i, cat.filters[i]),
          ),
        ),
        _sliderRow('الشدة', _intensity, (v) => setState(() => _intensity = v),
            min: 0, max: 1, fmt: (v) => '${(v * 100).round()}%'),
      ],
    );
  }

  Widget _adjustPanel() {
    return ListView(
      padding: const EdgeInsets.only(top: 4),
      children: [
        _sliderRow('السطوع', _brightness, (v) => setState(() => _brightness = v)),
        _sliderRow('التباين', _contrast, (v) => setState(() => _contrast = v)),
        _sliderRow('التشبع', _saturation, (v) => setState(() => _saturation = v)),
        _sliderRow('الدفء', _warmth, (v) => setState(() => _warmth = v)),
        _sliderRow('تظليل الحواف', _vignette, (v) => setState(() => _vignette = v), min: 0, max: 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run('جارٍ التحسين التلقائي...', () async {
                          final w = _work!;
                          return Work(await runEnhance(w.rgba, w.w, w.h), w.w, w.h);
                        }),
                icon: const Icon(Icons.auto_fix_high),
                label: const Text('تحسين تلقائي'),
              ),
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () => _run('جارٍ زيادة الحدة...', () async {
                          final w = _work!;
                          return Work(await runSharpen(w.rgba, w.w, w.h, 0.8), w.w, w.h);
                        }),
                icon: const Icon(Icons.deblur),
                label: const Text('زيادة الحدة'),
              ),
              TextButton.icon(
                onPressed: () => setState(() {
                  _brightness = _contrast = _saturation = _warmth = _vignette = 0;
                }),
                icon: const Icon(Icons.restart_alt_rounded),
                label: const Text('إعادة الضبط'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _textPanel() {
    final o = (_sel >= 0 && _sel < _texts.length) ? _texts[_sel] : null;
    final lang = o?.lang ?? _lang;
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      children: [
        Row(
          children: [
            FilledButton.icon(
              onPressed: _addText,
              icon: const Icon(Icons.add),
              label: const Text('نص جديد'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _texts.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (c, i) => ChoiceChip(
                    label: Text('نص ${i + 1}'),
                    selected: _sel == i,
                    onSelected: (_) => _selectText(i),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: languages.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (c, i) => ChoiceChip(
              label: Text(languages[i].name),
              selected: lang == languages[i].code,
              onSelected: (_) => _setLang(languages[i].code),
            ),
          ),
        ),
        if (o == null)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'أضف نصاً ثم اسحبه على الصورة. بإصبعين: تكبير وتدوير.',
              style: TextStyle(fontSize: 12),
            ),
          )
        else ...[
          const SizedBox(height: 8),
          TextField(
            controller: _textCtl,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
              labelText: 'النص',
            ),
            onChanged: (v) => setState(() => o.text = v),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: fontsFor(lang).length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (c, i) {
                final f = fontsFor(lang)[i];
                return ChoiceChip(
                  label: Text(f),
                  selected: o.font == f,
                  onSelected: (_) {
                    setState(() => o.font = f);
                    _warmFonts(f);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _palette.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (c, i) => GestureDetector(
                onTap: () => setState(() => o.color = _palette[i]),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: _palette[i],
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: o.color == _palette[i] ? Colors.cyanAccent : Colors.white38,
                      width: o.color == _palette[i] ? 3 : 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              FilterChip(label: const Text('عريض'), selected: o.bold, onSelected: (v) => setState(() => o.bold = v)),
              FilterChip(label: const Text('مائل'), selected: o.italic, onSelected: (v) => setState(() => o.italic = v)),
              FilterChip(label: const Text('ظل'), selected: o.shadow, onSelected: (v) => setState(() => o.shadow = v)),
              FilterChip(label: const Text('حدود'), selected: o.outline, onSelected: (v) => setState(() => o.outline = v)),
              FilterChip(label: const Text('خلفية'), selected: o.background, onSelected: (v) => setState(() => o.background = v)),
            ],
          ),
          _sliderRow('الحجم', o.size, (v) => setState(() => o.size = v),
              min: 0.02, max: 0.3, fmt: (v) => '${(v * 100).round()}'),
          _sliderRow('الدوران', o.rotation * 180 / math.pi,
              (v) => setState(() => o.rotation = v * math.pi / 180),
              min: -180, max: 180, fmt: (v) => '${v.round()}°'),
          _sliderRow('الشفافية', o.opacity, (v) => setState(() => o.opacity = v),
              min: 0.1, max: 1, fmt: (v) => '${(v * 100).round()}%'),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _texts.removeAt(_sel);
                _sel = _texts.isEmpty ? -1 : _texts.length - 1;
                _textCtl.text = _sel >= 0 ? _texts[_sel].text : '';
              }),
              icon: const Icon(Icons.delete_outline),
              label: const Text('حذف النص'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _brushPanel({required bool remove}) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      children: [
        if (!remove)
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _beautyModes.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (c, i) => ChoiceChip(
                label: Text(_beautyModes[i]),
                selected: _bmode == i,
                onSelected: (_) => setState(() => _bmode = i),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            remove
                ? 'غطِّ العنصر بالكامل بالفرشاة مع هامش بسيط حوله، ثم اضغط حذف.'
                : 'ارسم فوق الوجه أو اليد أو القدم (أو المنطقة المطلوبة) ثم اضغط تطبيق.',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        _sliderRow('الفرشاة', _brush, (v) => setState(() => _brush = v),
            min: 0.01, max: 0.12, fmt: (v) => '${(v * 100).round()}'),
        if (!remove)
          _sliderRow('القوة', _amount, (v) => setState(() => _amount = v),
              min: 0.05, max: 1, fmt: (v) => '${(v * 100).round()}%'),
        if (!remove && _bmode < 2)
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('التأثير على لون البشرة فقط', style: TextStyle(fontSize: 13)),
            value: _skinOnly,
            onChanged: (v) => setState(() => _skinOnly = v),
          ),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : (remove ? _applyRemove : _applyRetouch),
                icon: Icon(remove ? Icons.auto_fix_normal : Icons.face_retouching_natural),
                label: Text(remove ? 'حذف العنصر' : 'تطبيق'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
              icon: const Icon(Icons.layers_clear),
              label: const Text('مسح الرسم'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _transformPanel() {
    const ratios = <String, double>{
      '1:1': 1.0,
      '4:3': 4 / 3,
      '3:4': 3 / 4,
      '16:9': 16 / 9,
      '9:16': 9 / 16,
    };
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run('جارٍ التدوير...', () => transformWork(_work!, turns: 3)),
              icon: const Icon(Icons.rotate_left_rounded),
              label: const Text('تدوير يسار'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run('جارٍ التدوير...', () => transformWork(_work!, turns: 1)),
              icon: const Icon(Icons.rotate_right_rounded),
              label: const Text('تدوير يمين'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run('جارٍ القلب...', () => transformWork(_work!, flip: true)),
              icon: const Icon(Icons.flip_rounded),
              label: const Text('قلب أفقي'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('قص مركزي بنسبة:', style: TextStyle(fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final e in ratios.entries)
              ActionChip(
                label: Text(e.key),
                onPressed: _busy ? null : () => _run('جارٍ القص...', () => cropAspect(_work!, e.value)),
              ),
          ],
        ),
      ],
    );
  }

  double get _panelHeight => const [204.0, 204.0, 280.0, 210.0, 260.0, 190.0][_tab];

  Widget _panel() {
    final Widget body = switch (_tab) {
      0 => _filtersPanel(),
      1 => _adjustPanel(),
      2 => _textPanel(),
      3 => _brushPanel(remove: true),
      4 => _brushPanel(remove: false),
      _ => _transformPanel(),
    };
    return SizedBox(height: _panelHeight, child: body);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تعديل الصورة'),
        actions: [
          IconButton(
            tooltip: 'تراجع',
            onPressed: (_undo.isEmpty || _busy) ? null : _doUndo,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'حفظ في التحميلات',
            onPressed: (_busy || _img == null) ? null : _save,
            icon: const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(child: Container(color: Colors.black, child: _canvas())),
              _panel(),
              NavigationBar(
                height: 64,
                selectedIndex: _tab,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (i) => setState(() {
                  _tab = i;
                  _strokes.clear();
                }),
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.auto_awesome), label: 'فلاتر'),
                  NavigationDestination(icon: Icon(Icons.tune), label: 'ضبط'),
                  NavigationDestination(icon: Icon(Icons.text_fields), label: 'نص'),
                  NavigationDestination(icon: Icon(Icons.auto_fix_normal), label: 'حذف'),
                  NavigationDestination(icon: Icon(Icons.face_retouching_natural), label: 'تجميل'),
                  NavigationDestination(icon: Icon(Icons.crop_rotate), label: 'تحويل'),
                ],
              ),
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(_busyMsg),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StrokesPainter extends CustomPainter {
  final List<BrushStroke> strokes;
  final Color color;
  _StrokesPainter(this.strokes, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final p = Paint()
        ..color = color
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..strokeWidth = s.radius * 2 * size.width;
      if (s.pts.length == 1) {
        p.style = PaintingStyle.fill;
        canvas.drawCircle(
          Offset(s.pts.first.dx * size.width, s.pts.first.dy * size.height),
          s.radius * size.width,
          p,
        );
      } else {
        final path = Path()..moveTo(s.pts.first.dx * size.width, s.pts.first.dy * size.height);
        for (var i = 1; i < s.pts.length; i++) {
          path.lineTo(s.pts[i].dx * size.width, s.pts[i].dy * size.height);
        }
        canvas.drawPath(path, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
