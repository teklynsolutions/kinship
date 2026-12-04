import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Renders the avatar pin used for each person on the map: a white-ringed
/// circle with initials on a teardrop, matching the in-app avatar style.
class MarkerFactory {
  static final _cache = <String, BitmapDescriptor>{};

  static Future<BitmapDescriptor> avatar({required String initials, required Color color, bool dimmed = false, bool alert = false, double devicePixelRatio = 3}) async {
    final key = '$initials-${color.toARGB32()}-$dimmed-$alert-$devicePixelRatio';
    final cached = _cache[key];
    if (cached != null) return cached;

    const w = 56.0, h = 68.0, r = 24.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(devicePixelRatio);
    final center = const Offset(w / 2, r + 4);

    final ring = alert ? const Color(0xFFFF3B30) : const Color(0xFFFFFFFF);
    // Shadow
    canvas.drawCircle(center.translate(0, 2), r + 3, Paint()..color = const Color(0x33000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    // Pointer
    final pointer = Path()
      ..moveTo(w / 2 - 8, center.dy + r - 2)
      ..lineTo(w / 2, h - 2)
      ..lineTo(w / 2 + 8, center.dy + r - 2)
      ..close();
    canvas.drawPath(pointer, Paint()..color = ring);
    canvas.drawCircle(center, r + 3, Paint()..color = ring);
    final fill = dimmed ? Color.lerp(color, const Color(0xFF8E8E93), 0.6)! : color;
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = ui.Gradient.linear(center.translate(-r, -r), center.translate(r, r), [fill, Color.lerp(fill, const Color(0xFF000000), 0.2)!]),
    );
    final tp = TextPainter(
      text: TextSpan(text: initials.toUpperCase(), style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 18, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));

    final image = await recorder.endRecording().toImage((w * devicePixelRatio).round(), (h * devicePixelRatio).round());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final d = BitmapDescriptor.bytes(bytes!.buffer.asUint8List(), width: w, height: h);
    return _cache[key] = d;
  }
}

/// Muted, Apple-Maps-like styling for Google Maps (lighter roads, fewer POIs).
const mapStyleLight = '''
[
  {"elementType":"geometry","stylers":[{"color":"#f5f5f2"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#5f6368"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#ffffff"}]},
  {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.business","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#d9eccf"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#ffffff"}]},
  {"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#fdfcf8"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#fde293"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#f1c95b"}]},
  {"featureType":"transit","stylers":[{"visibility":"simplified"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#a9d3f5"}]}
]
''';

const mapStyleDark = '''
[
  {"elementType":"geometry","stylers":[{"color":"#1d1d1f"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#a1a1a6"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#1d1d1f"}]},
  {"featureType":"poi","elementType":"labels.icon","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.business","stylers":[{"visibility":"off"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#1f2b20"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#2c2c2e"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#4a4033"}]},
  {"featureType":"transit","stylers":[{"visibility":"simplified"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0e2a40"}]}
]
''';
