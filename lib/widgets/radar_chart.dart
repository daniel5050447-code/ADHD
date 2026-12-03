import 'dart:math';

import 'package:flutter/material.dart';

/// 꼭짓점 수가 값 개수와 같은 다각형 방사형 그래프 (6개면 6각형).
/// 값은 0.0~1.0, 맨 위 꼭짓점부터 시계 방향.
class RadarChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final Color color;
  final double size;

  const RadarChart({
    super.key,
    required this.values,
    required this.labels,
    this.color = const Color(0xFF8B7CF6),
    this.size = 280,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RadarPainter(
          values: values,
          labels: labels,
          color: color,
          gridColor: dark ? Colors.white24 : const Color(0xFFDCD6EE),
          labelColor: dark ? Colors.white : const Color(0xFF2D2A24),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final List<double> values;
  final List<String> labels;
  final Color color;
  final Color gridColor;
  final Color labelColor;

  _RadarPainter({
    required this.values,
    required this.labels,
    required this.color,
    required this.gridColor,
    required this.labelColor,
  });

  Offset _point(Offset c, double r, int i, int n) {
    final a = -pi / 2 + 2 * pi * i / n;
    return Offset(c.dx + r * cos(a), c.dy + r * sin(a));
  }

  Path _polygon(Offset c, double r, int n, [List<double>? scale]) {
    final path = Path();
    for (var i = 0; i < n; i++) {
      final p = _point(c, r * (scale?[i] ?? 1), i, n);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n < 3) return;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 40; // 바깥에 이름 자리

    final grid = Paint()
      ..color = gridColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final step in [0.25, 0.5, 0.75, 1.0]) {
      canvas.drawPath(_polygon(c, r * step, n), grid);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(c, _point(c, r, i, n), grid);
    }

    // 0점이면 가운데 한 점으로 모여 보이지 않으므로 최소 크기를 둔다.
    final scaled = values.map((v) => v.clamp(0.04, 1.0).toDouble()).toList();
    final shape = _polygon(c, r, n, scaled);
    canvas.drawPath(shape, Paint()..color = color.withValues(alpha: 0.28));
    canvas.drawPath(
        shape,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round);
    for (var i = 0; i < n; i++) {
      canvas.drawCircle(_point(c, r * scaled[i], i, n), 4, Paint()..color = color);
    }

    for (var i = 0; i < n; i++) {
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(color: labelColor, fontSize: 12.5, fontWeight: FontWeight.w700),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 80);
      final p = _point(c, r + 22, i, n);
      tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) =>
      old.values != values || old.labels != labels || old.color != color || old.gridColor != gridColor;
}
