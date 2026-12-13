import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/theme.dart';
import '../../devices/domain/models.dart';

/// Original procedural 3D geometry, projected to Flutter Canvas. No remote assets.
/// This is an illustrative digital twin, not a botanical health diagnosis.
class PlantScene extends StatefulWidget {
  const PlantScene({super.key, required this.device, this.interactive = true});
  final PlantDevice device;
  final bool interactive;
  @override
  State<PlantScene> createState() => _PlantSceneState();
}

class _PlantSceneState extends State<PlantScene>
    with SingleTickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 18),
  );
  double _rotation = .15, _zoom = 1;
  bool _dragging = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _idle.stop();
    } else if (!_idle.isAnimating) {
      _idle.repeat();
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: Semantics(
          label: 'Interactive procedural plant. Drag left or right to rotate. Actuator effects follow device telemetry.',
          child: MouseRegion(
            cursor: widget.interactive
                ? (_dragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab)
                : SystemMouseCursors.basic,
            child: GestureDetector(
              onHorizontalDragStart: widget.interactive
                  ? (_) => setState(() => _dragging = true)
                  : null,
              onHorizontalDragUpdate: widget.interactive
                  ? (details) =>
                        setState(() => _rotation += details.delta.dx * .009)
                  : null,
              onHorizontalDragEnd: widget.interactive
                  ? (_) => setState(() => _dragging = false)
                  : null,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _PlantPainter(
                    animation: _idle,
                    rotation: _rotation,
                    dragging: _dragging,
                    zoom: _zoom,
                    pump: _online && widget.device.active(Actuator.pump),
                    light: _online && widget.device.active(Actuator.led),
                    fan: _online && widget.device.active(Actuator.fan),
                    heater: _online && widget.device.active(Actuator.heater),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (widget.interactive)
        Positioned(
          right: 16,
          bottom: 18,
          child: Column(
            children: [
              _sceneButton(
                LucideIcons.plus,
                'Zoom in',
                () => setState(() => _zoom = (_zoom + .1).clamp(.8, 1.3)),
              ),
              const SizedBox(height: 6),
              _sceneButton(
                LucideIcons.minus,
                'Zoom out',
                () => setState(() => _zoom = (_zoom - .1).clamp(.8, 1.3)),
              ),
              const SizedBox(height: 6),
              _sceneButton(
                LucideIcons.rotateCcw,
                'Reset plant view',
                () => setState(() {
                  _rotation = .15;
                  _zoom = 1;
                }),
              ),
            ],
          ),
        ),
      Positioned(
        bottom: 20,
        left: 22,
        child: Row(
          children: [
            Icon(
              LucideIcons.moveHorizontal,
              size: 13,
              color: Palette.forest.withValues(alpha: .5),
            ),
            const SizedBox(width: 7),
            Text(
              'Drag to explore',
              style: TextStyle(
                fontSize: 10,
                color: Palette.forest.withValues(alpha: .6),
              ),
            ),
          ],
        ),
      ),
    ],
  );
  bool get _online => widget.device.onlineAt(DateTime.now().toUtc());
  Widget _sceneButton(IconData icon, String tooltip, VoidCallback onPressed) =>
      SizedBox(
        width: 32,
        height: 32,
        child: IconButton.filledTonal(
          onPressed: onPressed,
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: .65),
            foregroundColor: Palette.forest,
          ),
          icon: Icon(icon, size: 14),
        ),
      );
}

class _V {
  const _V(this.x, this.y, this.z);
  final double x, y, z;
  _V operator +(_V v) => _V(x + v.x, y + v.y, z + v.z);
  _V operator *(double k) => _V(x * k, y * k, z * k);
}

class _Leaf {
  const _Leaf(this.base, this.tip, this.width, this.roll, this.tint);
  final _V base, tip;
  final double width, roll, tint;
}

class _PlantPainter extends CustomPainter {
  _PlantPainter({
    required this.animation,
    required this.rotation,
    required this.dragging,
    required this.zoom,
    required this.pump,
    required this.light,
    required this.fan,
    required this.heater,
  }) : super(repaint: animation);
  final Animation<double> animation;
  final double rotation, zoom;
  final bool dragging;
  double get phase => animation.value * math.pi * 2;
  double get yaw => rotation + (dragging ? 0 : math.sin(phase) * .045);
  final bool pump, light, fan, heater;
  static const leaves = [
    _Leaf(_V(-6, 75, 10), _V(-126, 133, 42), 41, -.3, .1),
    _Leaf(_V(3, 89, 1), _V(126, 136, 12), 46, .1, -.05),
    _Leaf(_V(0, 133, -13), _V(-104, 212, -50), 50, .3, -.08),
    _Leaf(_V(0, 137, -18), _V(92, 222, -85), 44, -.3, -.15),
    _Leaf(_V(-5, 164, 0), _V(-64, 289, -32), 44, .5, .03),
    _Leaf(_V(1, 178, 4), _V(36, 323, -15), 48, -.1, .08),
    _Leaf(_V(0, 143, 12), _V(136, 252, 36), 54, -.3, .04),
    _Leaf(_V(-2, 136, 10), _V(-136, 244, 47), 55, .2, .12),
    _Leaf(_V(0, 115, 16), _V(-66, 198, 106), 48, .5, .06),
    _Leaf(_V(0, 116, 12), _V(76, 207, 110), 53, -.4, -.04),
    _Leaf(_V(0, 184, 10), _V(-38, 280, 96), 50, -.1, .09),
    _Leaf(_V(0, 109, 12), _V(12, 152, 128), 44, .2, -.07),
  ];
  _V rotate(_V v) => _V(
    v.x * math.cos(yaw) + v.z * math.sin(yaw),
    v.y,
    -v.x * math.sin(yaw) + v.z * math.cos(yaw),
  );
  Offset project(_V v) {
    final r = rotate(v), p = 850 / (850 - r.z);
    return Offset(r.x * p, -r.y * p + r.z * .12);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 390, size.height / 510) * zoom;
    canvas.save();
    canvas.translate(size.width * .5, size.height * .715);
    canvas.scale(scale);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(4, 134), width: 240, height: 32),
      Paint()
        ..color = Palette.forest.withValues(alpha: .12)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    if (light || heater) {
      canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, -85), width: 310, height: 390),
        Paint()
          ..shader = RadialGradient(
            colors: [
              (heater ? const Color(0xFFE9B279) : const Color(0xFFCDDD81))
                  .withValues(alpha: .30),
              Colors.transparent,
            ],
          ).createShader(const Rect.fromLTWH(-180, -300, 360, 430)),
      );
    }
    // Back of the rim, soil, and curved taper are separate surfaces.
    canvas.drawOval(
      const Rect.fromLTWH(-69, -16, 138, 32),
      Paint()..color = const Color(0xFFCDCAC0),
    );
    canvas.drawOval(
      const Rect.fromLTWH(-61, -11, 122, 25),
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF655849), Color(0xFF302D23)],
        ).createShader(const Rect.fromLTWH(-61, -11, 122, 25)),
    );
    final sorted = leaves.toList()
      ..sort((a, b) => rotate(a.tip).z.compareTo(rotate(b.tip).z));
    for (var i = 0; i < sorted.length; i++) {
      _drawLeaf(canvas, sorted[i], i);
    }
    final pot = Path()
      ..moveTo(-68, 0)
      ..cubicTo(-65, 39, -57, 101, -51, 115)
      ..cubicTo(-36, 134, 37, 134, 51, 115)
      ..cubicTo(57, 100, 65, 38, 68, 0)
      ..cubicTo(41, 16, -41, 16, -68, 0)
      ..close();
    canvas.drawPath(
      pot,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Color(0xFFCBC8BA),
            Color(0xFFF0EEE4),
            Color(0xFFE5E2D6),
            Color(0xFFBBB9AC),
          ],
          stops: [0, .3, .65, 1],
        ).createShader(const Rect.fromLTWH(-70, 0, 140, 130)),
    );
    canvas.save();
    canvas.clipPath(pot);
    for (var i = -64; i < 68; i += 4) {
      canvas.drawLine(
        Offset(i.toDouble(), 10),
        Offset(i * .75, 128),
        Paint()
          ..color = const Color(0xFF9B9A88).withValues(alpha: .13)
          ..strokeWidth = .7,
      );
    }
    canvas.restore();
    final rim = Path()
      ..moveTo(-68, -2)
      ..cubicTo(-42, 14, 42, 14, 68, -2)
      ..lineTo(67, 5)
      ..cubicTo(39, 22, -39, 22, -67, 5)
      ..close();
    canvas.drawPath(rim, Paint()..color = const Color(0xFFE4E0D4));
    if (pump) {
      for (var i = 0; i < 14; i++) {
        final t = (phase * 5 + i * .41) % 1;
        final x = -104 + t * 75, y = -140 + t * t * 137;
        canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 3.5, height: 6),
          Paint()..color = const Color(0xFF79B9CC).withValues(alpha: .8),
        );
      }
    }
    if (heater) {
      for (var i = 0; i < 3; i++) {
        final path = Path()..moveTo(84 + i * 11, -5);
        for (var k = 0; k < 40; k++) {
          path.lineTo(
            84 + i * 11 + math.sin(k / 7 + phase * 8) * 3,
            -5 - k * 2,
          );
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = const Color(0xFFD3985C).withValues(alpha: .3)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3,
        );
      }
    }
    canvas.restore();
  }

  void _drawLeaf(Canvas canvas, _Leaf leaf, int index) {
    final sway = math.sin(phase * (fan ? 20 : 2) + index) * (fan ? 6 : 1.1);
    final tip = leaf.tip + _V(sway, 0, 0);
    final stemBase = _V(0, 0, 0);
    final stem = Path()..moveTo(project(stemBase).dx, project(stemBase).dy);
    final control = project(_V(leaf.base.x, leaf.base.y * .8, leaf.base.z));
    final base = project(leaf.base);
    stem.quadraticBezierTo(control.dx, control.dy, base.dx, base.dy);
    canvas.drawPath(
      stem,
      Paint()
        ..color = const Color(0xFF4E6540)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8,
    );
    final dx = tip.x - leaf.base.x, dy = tip.y - leaf.base.y;
    final len = math.sqrt(dx * dx + dy * dy), ux = -dy / len, uy = dx / len;
    _V point(double t, double s, {bool split = true}) {
      var width = math.pow(math.sin(math.pi * t), .8).toDouble() * leaf.width;
      // Deep marginal sinuses suggest Monstera lobes without an external texture.
      if (split) {
        for (final lobe in [.24, .41, .58, .74]) {
          width *= 1 - .60 * math.exp(-math.pow((t - lobe) / .026, 2));
        }
      }
      final bend = math.sin(math.pi * t) * 17;
      return _V(
        leaf.base.x + dx * t + ux * width * s,
        leaf.base.y + dy * t + uy * width * s,
        leaf.base.z +
            (tip.z - leaf.base.z) * t +
            bend * s.abs() +
            leaf.roll * width * s,
      );
    }

    final path = Path();
    final start = project(point(0, -1));
    path.moveTo(start.dx, start.dy);
    for (var i = 1; i <= 70; i++) {
      final p = project(point(i / 70, -1));
      path.lineTo(p.dx, p.dy);
    }
    for (var i = 70; i >= 0; i--) {
      final p = project(point(i / 70, 1));
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    final lightness = (leaf.tint + math.sin(yaw + index) * .04).clamp(-.2, .2);
    Color shade(Color c) => HSLColor.fromColor(c)
        .withLightness(
          (HSLColor.fromColor(c).lightness + lightness).clamp(.10, .55),
        )
        .toColor();
    canvas.drawShadow(
      path,
      const Color(0xFF162B16).withValues(alpha: .20),
      3,
      true,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            shade(const Color(0xFF64874E)),
            shade(const Color(0xFF2C5737)),
            shade(const Color(0xFF153E2B)),
          ],
          stops: const [0, .45, 1],
        ).createShader(path.getBounds()),
    );
    final midrib = Path()..moveTo(base.dx, base.dy);
    for (var i = 1; i <= 20; i++) {
      final p = project(point(i / 20, 0));
      midrib.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      midrib,
      Paint()
        ..color = const Color(0xFFB3C18A).withValues(alpha: .45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9,
    );
    canvas.save();
    canvas.clipPath(path);
    for (final t in [.18, .34, .50, .66, .82]) {
      final p = project(point(t, 0));
      for (final side in [-1.0, 1.0]) {
        final end = project(point((t + .09).clamp(0, 1), side, split: false));
        final vein = Path()
          ..moveTo(p.dx, p.dy)
          ..quadraticBezierTo(
            p.dx * .6 + end.dx * .4,
            p.dy * .4 + end.dy * .6,
            end.dx,
            end.dy,
          );
        canvas.drawPath(
          vein,
          Paint()
            ..color = const Color(0xFFA6B884).withValues(alpha: .20)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .55,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PlantPainter oldDelegate) =>
      oldDelegate.animation != animation ||
      oldDelegate.rotation != rotation ||
      oldDelegate.dragging != dragging ||
      oldDelegate.zoom != zoom ||
      oldDelegate.pump != pump ||
      oldDelegate.light != light ||
      oldDelegate.fan != fan ||
      oldDelegate.heater != heater;
}
