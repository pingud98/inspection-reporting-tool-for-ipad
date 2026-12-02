import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen photo annotator.
///
/// The photo is displayed with a manually computed "contain" fit and pencil
/// strokes are painted on top. Strokes are kept in image pixel coordinates so
/// the exported PNG matches the original photo exactly.
class AnnotatePhotoScreen extends StatefulWidget {
  const AnnotatePhotoScreen({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  State<AnnotatePhotoScreen> createState() => _AnnotatePhotoScreenState();
}

class _AnnotatePhotoScreenState extends State<AnnotatePhotoScreen> {
  static const Color _canvasBackground = Color(0xFF202124);
  static const List<_PaletteColor> _palette = <_PaletteColor>[
    _PaletteColor(Color(0xFFE53935), 'Red'),
    _PaletteColor(Color(0xFFFDD835), 'Yellow'),
    _PaletteColor(Color(0xFF000000), 'Black'),
    _PaletteColor(Color(0xFFFFFFFF), 'White'),
  ];
  static const List<double> _widthFractions = <double>[0.005, 0.01, 0.02];

  final GlobalKey _canvasKey = GlobalKey();
  final _RepaintNotifier _repaint = _RepaintNotifier();
  final List<_Stroke> _strokes = <_Stroke>[];

  ui.Image? _image;
  Object? _error;
  bool _saving = false;

  Color _color = _palette.first.color;
  double _widthFraction = 0.01;

  int? _activePointer;
  bool _activePointerIsTouch = false;
  bool _activePointerIsStylus = false;
  _Stroke? _activeStroke;
  bool _stylusSeen = false;

  @override
  void initState() {
    super.initState();
    _decodeImage();
  }

  @override
  void dispose() {
    _image?.dispose();
    _repaint.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Image loading
  // ---------------------------------------------------------------------------

  Future<void> _decodeImage() async {
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _image = frame.image);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    } finally {
      codec?.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // Drawing
  // ---------------------------------------------------------------------------

  Size? _canvasSize() {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.size;
  }

  void _onPointerDown(PointerDownEvent event) {
    final image = _image;
    if (image == null || _saving) return;

    final isStylus =
        event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
    if (isStylus) _stylusSeen = true;

    // Palm rejection: after the pencil has been used, fingers never draw.
    if (_stylusSeen && event.kind == PointerDeviceKind.touch) return;

    if (_activePointer != null) {
      // Let the pencil take over from a palm that started drawing first.
      if (!isStylus || !_activePointerIsTouch) return;
      final palmStroke = _activeStroke;
      _activeStroke = null;
      _activePointer = null;
      _activePointerIsTouch = false;
      _activePointerIsStylus = false;
      if (palmStroke != null) {
        setState(() => _strokes.remove(palmStroke));
        _repaint.ping();
      }
    }

    final size = _canvasSize();
    if (size == null || size.isEmpty) return;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final fittedRect = _containRect(size, imageSize);
    if (!fittedRect.contains(event.localPosition)) return;

    final point = _toImagePoint(event.localPosition, size, image);
    final stroke = _Stroke(color: _color)
      ..points.add(
        _StrokePoint(point, _widthFor(image, isStylus, event.pressure)),
      );

    _activePointer = event.pointer;
    _activePointerIsTouch = event.kind == PointerDeviceKind.touch;
    _activePointerIsStylus = isStylus;
    setState(() {
      _strokes.add(stroke);
      _activeStroke = stroke;
    });
    _repaint.ping();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer) return;
    final image = _image;
    final stroke = _activeStroke;
    if (image == null || stroke == null) return;

    final size = _canvasSize();
    if (size == null || size.isEmpty) return;
    final point = _toImagePoint(event.localPosition, size, image);
    if (stroke.points.isNotEmpty) {
      final last = stroke.points.last.offset;
      if ((point - last).distance < 0.5) return;
    }

    stroke.points.add(
      _StrokePoint(
        point,
        _widthFor(image, _activePointerIsStylus, event.pressure),
      ),
    );
    _repaint.ping();
  }

  void _endStroke(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _activePointerIsTouch = false;
    _activePointerIsStylus = false;
    _activeStroke = null;
    _repaint.ping();
  }

  /// Converts a position in the drawing area to image pixel coordinates,
  /// clamped to the image edges.
  Offset _toImagePoint(Offset local, Size canvasSize, ui.Image image) {
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final fittedRect = _containRect(canvasSize, imageSize);
    final scale = fittedRect.width / imageSize.width;
    final dx = (local.dx - fittedRect.left) / scale;
    final dy = (local.dy - fittedRect.top) / scale;
    return Offset(
      dx.clamp(0.0, imageSize.width).toDouble(),
      dy.clamp(0.0, imageSize.height).toDouble(),
    );
  }

  double _widthFor(ui.Image image, bool isStylus, double pressure) {
    final base = image.width * _widthFraction;
    if (!isStylus) return base;
    return base * pressure.clamp(0.3, 1.5).toDouble();
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() {
      final removed = _strokes.removeLast();
      if (identical(removed, _activeStroke)) _activeStroke = null;
    });
    _repaint.ping();
  }

  void _clear() {
    if (_strokes.isEmpty) return;
    setState(() {
      _strokes.clear();
      _activeStroke = null;
    });
    _repaint.ping();
  }

  // ---------------------------------------------------------------------------
  // Saving
  // ---------------------------------------------------------------------------

  Future<void> _save() async {
    final image = _image;
    if (image == null || _saving) return;
    setState(() => _saving = true);

    ui.Picture? picture;
    ui.Image? rendered;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawImage(
        image,
        Offset.zero,
        Paint()..filterQuality = FilterQuality.high,
      );
      _paintStrokes(canvas, _strokes, Offset.zero, 1.0);
      picture = recorder.endRecording();
      rendered = await picture.toImage(image.width, image.height);
      final byteData = await rendered.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw StateError('Could not encode the annotated photo.');
      }
      final bytes = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(bytes);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save drawing: $error')));
    } finally {
      picture?.dispose();
      rendered?.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Annotate photo'),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: (image == null || _saving) ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_saving) const LinearProgressIndicator(minHeight: 2),
          Expanded(child: _buildCanvas(context)),
          if (image != null) _buildToolbar(context),
        ],
      ),
    );
  }

  Widget _buildCanvas(BuildContext context) {
    final image = _image;
    if (image == null) {
      final error = _error;
      if (error != null) {
        return _ErrorView(
          error: error,
          onClose: () => Navigator.of(context).pop(),
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    return ColoredBox(
      color: _canvasBackground,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Listener(
          key: _canvasKey,
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _endStroke,
          onPointerCancel: _endStroke,
          child: SizedBox.expand(
            child: CustomPaint(
              painter: _AnnotationPainter(
                image: image,
                strokes: _strokes,
                repaint: _repaint,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolbar(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Wrap(
            spacing: 16,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in _palette)
                    _ColorSwatch(
                      color: entry.color,
                      label: entry.name,
                      selected: _color == entry.color,
                      onTap: () => setState(() => _color = entry.color),
                    ),
                ],
              ),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final fraction in _widthFractions)
                    _WidthButton(
                      fraction: fraction,
                      selected: _widthFraction == fraction,
                      onTap: () => setState(() => _widthFraction = fraction),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: _strokes.isEmpty ? null : _undo,
                    icon: const Icon(Icons.undo),
                    tooltip: 'Undo',
                  ),
                  IconButton(
                    onPressed: _strokes.isEmpty ? null : _clear,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    tooltip: 'Clear',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Painting
// -----------------------------------------------------------------------------

/// Returns the largest rect of [content]'s aspect ratio that fits in [bounds],
/// centred (the equivalent of `BoxFit.contain`).
Rect _containRect(Size bounds, Size content) {
  if (bounds.isEmpty || content.isEmpty) return Rect.zero;
  final scale = math.min(
    bounds.width / content.width,
    bounds.height / content.height,
  );
  final width = content.width * scale;
  final height = content.height * scale;
  return Rect.fromLTWH(
    (bounds.width - width) / 2,
    (bounds.height - height) / 2,
    width,
    height,
  );
}

void _paintStrokes(
  Canvas canvas,
  List<_Stroke> strokes,
  Offset origin,
  double scale,
) {
  for (final stroke in strokes) {
    _paintStroke(canvas, stroke, origin, scale);
  }
}

void _paintStroke(Canvas canvas, _Stroke stroke, Offset origin, double scale) {
  final points = stroke.points;
  if (points.isEmpty) return;

  final paint = Paint()
    ..color = stroke.color
    ..isAntiAlias = true
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  if (points.length == 1) {
    final point = points.first;
    canvas.drawCircle(
      origin + point.offset * scale,
      math.max(point.width * scale / 2, 0.5),
      paint..style = PaintingStyle.fill,
    );
    return;
  }

  paint.style = PaintingStyle.stroke;
  for (var i = 1; i < points.length; i++) {
    final previous = points[i - 1];
    final current = points[i];
    paint.strokeWidth = math.max(
      (previous.width + current.width) / 2 * scale,
      0.5,
    );
    canvas.drawLine(
      origin + previous.offset * scale,
      origin + current.offset * scale,
      paint,
    );
  }
}

class _AnnotationPainter extends CustomPainter {
  _AnnotationPainter({
    required this.image,
    required this.strokes,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final ui.Image image;
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final fittedRect = _containRect(size, imageSize);
    if (fittedRect.isEmpty) return;

    canvas.drawImageRect(
      image,
      Offset.zero & imageSize,
      fittedRect,
      Paint()..filterQuality = FilterQuality.high,
    );

    final scale = fittedRect.width / imageSize.width;
    canvas.save();
    canvas.clipRect(fittedRect);
    _paintStrokes(canvas, strokes, fittedRect.topLeft, scale);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AnnotationPainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.strokes != strokes;
  }
}

// -----------------------------------------------------------------------------
// Data and helpers
// -----------------------------------------------------------------------------

class _Stroke {
  _Stroke({required this.color});

  final Color color;
  final List<_StrokePoint> points = <_StrokePoint>[];
}

class _StrokePoint {
  const _StrokePoint(this.offset, this.width);

  /// Position in image pixel coordinates.
  final Offset offset;

  /// Stroke width in image pixels.
  final double width;
}

class _PaletteColor {
  const _PaletteColor(this.color, this.name);

  final Color color;
  final String name;
}

class _RepaintNotifier extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final checkColor = color.computeLuminance() > 0.5
        ? Colors.black
        : Colors.white;
    return Tooltip(
      message: label,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 3 : 1,
            ),
          ),
          child: selected
              ? Icon(Icons.check, size: 20, color: checkColor)
              : null,
        ),
      ),
    );
  }
}

class _WidthButton extends StatelessWidget {
  const _WidthButton({
    required this.fraction,
    required this.selected,
    required this.onTap,
  });

  final double fraction;
  final bool selected;
  final VoidCallback onTap;

  String get _label {
    if (fraction <= 0.005 + 1e-9) return 'Thin';
    if (fraction >= 0.02 - 1e-9) return 'Thick';
    return 'Medium';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strokeHeight = math.max(2.0, fraction * 600);
    return Tooltip(
      message: _label,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Container(
          width: 44,
          height: 40,
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Container(
              width: 22,
              height: strokeHeight,
              decoration: BoxDecoration(
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
                borderRadius: BorderRadius.circular(strokeHeight / 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.error, required this.onClose});

  final Object error;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 56,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              'Could not open this photo',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: onClose, child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}
