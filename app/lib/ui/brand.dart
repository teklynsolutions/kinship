import 'package:cupertino_ui/cupertino_ui.dart';

import '../core/theme/tokens.dart';

/// The Kinship mark: three overlapping rings (a circle of people) on a violet tile.
class KinshipMark extends StatelessWidget {
  const KinshipMark({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.2237), // iOS app-icon squircle ratio
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B6CFF), Color(0xFF4A35E0)]),
        boxShadow: [BoxShadow(color: const Color(0xFF5B4CF0).withValues(alpha: 0.35), blurRadius: size * 0.3, offset: Offset(0, size * 0.1))],
      ),
      child: CustomPaint(painter: _RingsPainter()),
    );
  }
}

class _RingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.07
      ..color = const Color(0xFFFFFFFF);
    final r = size.width * 0.17;
    final c = size.center(Offset.zero);
    for (final o in [Offset(0, -r * 0.62), Offset(-r * 0.62, r * 0.42), Offset(r * 0.62, r * 0.42)]) {
      canvas.drawCircle(c + o, r, paint);
    }
    canvas.drawCircle(c, size.width * 0.045, Paint()..color = const Color(0xFFFFFFFF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

extension BrandColor on BuildContext {
  Color get brand => KColors.brand.resolveFrom(this);
}
