import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'data.dart';

const bg = Color(0xFFF4F6FA);
const ink = Color(0xFF111827);
const muted = Color(0xFF4B5563);
const accent = Color(0xFF1F5EFF);
const amber = Color(0xFF9A5B00);
const line = Color(0xFFE5E9F2);

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<bool> confirm(BuildContext c, String message) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(content: Text(message), actions: [
        TextButton(
            onPressed: () => Navigator.pop(d, false), child: const Text('취소')),
        FilledButton(
            onPressed: () => Navigator.pop(d, true), child: const Text('확인')),
      ]),
    ) ??
    false;

Future<T?> push<T>(BuildContext c, Widget w) =>
    Navigator.push<T>(c, MaterialPageRoute(builder: (_) => w));

double? number(TextEditingController c) =>
    double.tryParse(c.text.replaceAll(',', '').trim());

Future<void> dial(BuildContext c, String phone) async {
  final n = phone.replaceAll(RegExp(r'[^0-9+*#]'), '');
  var ok = false;
  if (n.isNotEmpty) {
    try {
      ok = await launchUrl(Uri(scheme: 'tel', path: n));
    } catch (_) {}
  }
  if (!ok && c.mounted) toast(c, '전화번호를 확인해 주세요.');
}

/// 흰 카드. 누를 수 있게도 만듭니다.
class Panel extends StatelessWidget {
  const Panel(
      {super.key,
      required this.child,
      this.onTap,
      this.color = Colors.white,
      this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10)});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        elevation: 1,
        shadowColor: const Color(0x33111827),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

InputDecoration field(String label, {Widget? suffix}) => InputDecoration(
      labelText: label,
      suffixIcon: suffix,
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );

/// 입력칸 두 개를 나란히
Widget pair(Widget a, Widget b) =>
    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: a),
      const SizedBox(width: 8),
      Expanded(child: b),
    ]);

Widget formPage(String title, List<Widget> children, VoidCallback onSave) =>
    Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 24), children: [
        for (final w in children)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: w),
        FilledButton(
            onPressed: onSave,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            child: const Text('저장', style: TextStyle(fontSize: 18))),
      ]),
    );

Widget dateTile(BuildContext context, String label, DateTime? value,
        ValueChanged<DateTime> onPick) =>
    OutlinedButton(
      style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          backgroundColor: Colors.white),
      child: Text(
          '$label ${value == null ? '선택' : ymd.format(value)}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13)),
      onPressed: () async {
        final d = await showDatePicker(
            context: context,
            initialDate: value ?? DateTime.now(),
            firstDate: DateTime(2000),
            lastDate: DateTime(2101));
        if (d != null) onPick(d);
      },
    );

// ---------------------------------------------------------------- 차 그림
const carTypes = ['세단', 'SUV', '미니밴', '해치백', '경차', '트럭'];
const carColors = <String, Color>{
  '흰색': Color(0xFFFFFFFF),
  '검정': Color(0xFF222B3A),
  '은색': Color(0xFFC9CED6),
  '회색': Color(0xFF6B7280),
  '빨강': Color(0xFFDC2626),
  '파랑': Color(0xFF2563EB),
  '남색': Color(0xFF1E3A8A),
  '초록': Color(0xFF15803D),
  '베이지': Color(0xFFD8C3A0),
  '갈색': Color(0xFF7C4A2D),
};

class CarPainter extends CustomPainter {
  CarPainter(this.type, this.color);
  final int type;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 200 x 90 좌표로 그립니다.
    final s = (size.width / 200 < size.height / 90)
        ? size.width / 200
        : size.height / 90;
    canvas.translate((size.width - 200 * s) / 2, (size.height - 90 * s) / 2);
    canvas.scale(s);
    final body = Path();
    final glass = Path();
    void poly(Path path, List<double> v) {
      path.moveTo(v[0], v[1]);
      for (var i = 2; i < v.length; i += 2) {
        path.lineTo(v[i], v[i + 1]);
      }
      path.close();
    }

    var x1 = 45.0, x2 = 155.0;
    switch (type) {
      case 1: // SUV
        poly(body, [10, 68, 10, 46, 28, 42, 48, 18, 140, 18, 162, 42, 188, 48, 192, 68]);
        poly(glass, [52, 24, 96, 24, 96, 41, 39, 41]);
        poly(glass, [104, 24, 136, 24, 151, 41, 104, 41]);
        break;
      case 2: // 미니밴
        poly(body, [8, 68, 10, 22, 22, 14, 138, 14, 172, 42, 192, 50, 192, 68]);
        poly(glass, [20, 22, 66, 22, 66, 40, 20, 40]);
        poly(glass, [74, 22, 134, 22, 156, 40, 74, 40]);
        break;
      case 3: // 해치백
        poly(body, [18, 68, 22, 46, 46, 22, 122, 22, 150, 43, 180, 49, 184, 68]);
        poly(glass, [50, 28, 92, 28, 92, 42, 36, 42]);
        poly(glass, [100, 28, 119, 28, 137, 42, 100, 42]);
        x1 = 50;
        x2 = 150;
        break;
      case 4: // 경차
        poly(body, [36, 68, 38, 40, 54, 16, 126, 16, 148, 40, 164, 48, 166, 68]);
        poly(glass, [57, 23, 96, 23, 96, 40, 46, 40]);
        poly(glass, [104, 23, 122, 23, 137, 40, 104, 40]);
        x1 = 64;
        x2 = 140;
        break;
      case 5: // 트럭
        poly(body, [8, 68, 8, 42, 112, 42, 112, 18, 158, 18, 176, 42, 192, 48, 192, 68]);
        poly(glass, [120, 25, 154, 25, 166, 41, 120, 41]);
        break;
      default: // 세단
        body.moveTo(10, 68);
        body.lineTo(10, 52);
        body.quadraticBezierTo(12, 46, 28, 44);
        body.lineTo(58, 42);
        body.quadraticBezierTo(72, 22, 92, 21);
        body.lineTo(122, 21);
        body.quadraticBezierTo(138, 22, 154, 43);
        body.lineTo(180, 47);
        body.quadraticBezierTo(192, 50, 192, 60);
        body.lineTo(192, 68);
        body.close();
        poly(glass, [66, 41, 80, 28, 104, 26, 104, 41]);
        poly(glass, [110, 26, 128, 28, 145, 41, 110, 41]);
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF334155);
    canvas.drawPath(body, Paint()..color = color);
    canvas.drawPath(body, edge);
    canvas.drawPath(glass, Paint()..color = const Color(0xFFBFD3F2));
    canvas.drawPath(glass, edge);
    for (final x in [x1, x2]) {
      canvas.drawCircle(Offset(x, 68), 15, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(x, 68), 13, Paint()..color = const Color(0xFF1F2937));
      canvas.drawCircle(Offset(x, 68), 5, Paint()..color = const Color(0xFFCBD5E1));
    }
  }

  @override
  bool shouldRepaint(CarPainter old) => old.type != type || old.color != color;
}

Widget carArt(int type, int color) => CustomPaint(
    painter: CarPainter(type, carColors.values.elementAt(color % carColors.length)),
    child: const SizedBox.expand());
