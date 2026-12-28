import 'dart:math';
import 'package:flutter/material.dart';

class SparklineChart extends StatelessWidget {
  final List<double> values;
  final double height;
  final Color lineColor;

  const SparklineChart({
    super.key,
    required this.values,
    this.height = 46,
    this.lineColor = const Color(0xFFF4F4F6),
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _SparklinePainter(values, lineColor),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  _SparklinePainter(this.values, this.lineColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) {
      final baseline = Paint()
        ..color = const Color(0x18FFFFFF)
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(0, size.height - 6),
        Offset(size.width, size.height - 6),
        baseline,
      );
      return;
    }

    final maxVal = max(40.0, values.reduce(max));
    final step = size.width / (values.length - 1);
    final pts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = i * step;
      final clamped = values[i].clamp(0.0, maxVal);
      final y = (size.height - 6) - (clamped / maxVal) * (size.height - 12);
      pts.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    final fillPath = Path()
      ..moveTo(pts.first.dx, size.height)
      ..lineTo(pts.first.dx, pts.first.dy);

    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      fillPath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    fillPath.lineTo(pts.last.dx, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.22),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(linePath, linePaint);

    // Subtle live endpoint indicator
    final last = pts.last;
    canvas.drawCircle(
      last,
      4.5,
      Paint()..color = const Color(0xFFE05532).withValues(alpha: 0.32),
    );
    canvas.drawCircle(
      last,
      2.3,
      Paint()..color = const Color(0xFFE05532),
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.lineColor != lineColor;
}
