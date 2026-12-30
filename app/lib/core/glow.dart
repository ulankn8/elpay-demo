import 'package:flutter/material.dart';

/// Одно цветное пятно свечения: где стоит и куда плывёт.
@immutable
class GlowSpot {
  const GlowSpot(
    this.color, {
    required this.size,
    required this.anchor,
    this.shift = Offset.zero,
    required this.drift,
    this.grow = 1,
  });

  final Color color;
  final double size;

  /// Центр пятна: точка области плюс сдвиг в пикселях.
  final Alignment anchor;
  final Offset shift;

  /// Куда приплывёт и во сколько раз вырастет.
  final Offset drift;
  final double grow;
}

/// Цветное свечение под содержимым: размытые пятна медленно плывут и замирают.
///
/// Движение конечное: на главной человек проводит минуты, и вечная анимация
/// всё это время грела бы телефон. Размытие заменено градиентом — на глаз то
/// же самое, а рисуется без отдельного слоя, что заметно на дешёвых экранах.
class Glow extends StatefulWidget {
  const Glow({super.key, required this.spots, this.time = const Duration(seconds: 11)});
  final List<GlowSpot> spots;
  final Duration time;

  @override
  State<Glow> createState() => _GlowState();
}

class _GlowState extends State<Glow> with SingleTickerProviderStateMixin {
  late final _drift = AnimationController(vsync: this, duration: widget.time);
  late final _eased = _drift.drive(CurveTween(curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // «Уменьшить движение» в настройках телефона: пятна просто стоят.
    if (MediaQuery.disableAnimationsOf(context)) {
      _drift.value = 0;
    } else if (_drift.isDismissed) {
      _drift.forward();
    }
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _GlowPainter(widget.spots, _eased),
          ),
        ),
      );
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.spots, this.drift) : super(repaint: drift);
  final List<GlowSpot> spots;
  final Animation<double> drift;

  /// На сколько размытие расходится за край круга.
  static const _soft = 64.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = drift.value;
    for (final spot in spots) {
      final center = spot.anchor.alongSize(size) + spot.shift + spot.drift * t;
      final scale = 1 + (spot.grow - 1) * t;
      final edge = spot.size / 2 * scale, soft = _soft * scale;
      final radius = edge + soft;
      final a = spot.color.a;
      // Профиль размытого круга: в середине полный цвет, на краю половина.
      Color at(double part) => spot.color.withValues(alpha: a * part);
      double stop(double distance) => (distance / radius).clamp(0, 1);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [at(1), at(.94), at(.78), at(.46), at(.18), at(.05), at(0)],
            stops: [
              0,
              stop(edge - soft * .85),
              stop(edge - soft * .45),
              stop(edge),
              stop(edge + soft * .45),
              stop(edge + soft * .75),
              1,
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.spots != spots || old.drift != drift;
}
