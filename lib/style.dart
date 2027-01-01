import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data.dart';

/// 첫 화면과 주유·정비 기록 화면이 함께 쓰는 모양.
const deep = Color(0xFF0B1430);
const sub = Color(0xFF3D4A66);
const blue = Color(0xFF0F4FE0);
const blueDark = Color(0xFF0B43C4);
const hair = Color(0xFFE8EDF8);
const blueGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF2C8BFA), Color(0xFF0F55DC), Color(0xFF0A43BE)],
  stops: [0, 0.5, 1],
);

/// 아이콘 색과 그 뒤 동그라미 색
typedef Tone = (Color, Color);
const Tone greenTone = (Color(0xFF087A45), Color(0xFFD5F2E1));
const Tone blueTone = (blue, Color(0xFFDCE8FF));
const Tone tealTone = (Color(0xFF0A7C83), Color(0xFFD2F1F0));
const Tone orangeTone = (Color(0xFFB86200), Color(0xFFFFECD2));

TextStyle heavy(double size, {Color color = deep}) => TextStyle(
  fontSize: size,
  height: 1.25,
  color: color,
  letterSpacing: -size * 0.02,
  fontWeight: FontWeight.w800,
);

const small = TextStyle(
  fontSize: 13.5,
  height: 1.3,
  color: sub,
  fontWeight: FontWeight.w500,
);

/// 한 줄에 안 들어가면 줄여서 보여 줍니다.
Widget fit(
  String t,
  TextStyle style, {
  Alignment align = Alignment.centerLeft,
}) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: align,
  child: Text(t, maxLines: 1, style: style),
);

/// 연한 하늘색 바탕과 오른쪽 위 물결
class Backdrop extends StatelessWidget {
  const Backdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFF8FAFF), Color(0xFFEEF3FF), Color(0xFFF7F9FF)],
      ),
    ),
    child: CustomPaint(
      painter: _Swoosh(),
      child: SizedBox.expand(child: child),
    ),
  );
}

class _Swoosh extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    const h = 320.0;
    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xB3D3E1FF), Color(0x00D3E1FF)],
      ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.2, h)
        ..cubicTo(w * 0.36, h * 0.37, w * 0.64, h * 0.07, w, 0)
        ..lineTo(w, h)
        ..close(),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.53, h)
        ..cubicTo(w * 0.61, h * 0.5, w * 0.78, h * 0.23, w, h * 0.15)
        ..lineTo(w, h)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_Swoosh old) => false;
}

/// 둥근 흰 칸
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.onTap,
    this.height,
    this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double? height;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A284696),
          blurRadius: 12,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// 보험 칸과 같은 파란 칸: 아이콘 | 작은 글씨, 큰 글씨 | 버튼
class BlueCard extends StatelessWidget {
  const BlueCard({
    super.key,
    required this.icon,
    required this.label,
    required this.title,
    required this.trailing,
    this.note = '',
    this.onTap,
    this.height,
  });
  final IconData icon;
  final String label, title, note;
  final Widget trailing;
  final VoidCallback? onTap;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final white = small.copyWith(color: Colors.white, fontSize: 12.5);
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: blueGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x400F4FE0),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: CustomPaint(
            painter: _Wave(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 11, 12, 11),
              child: Row(
                children: [
                  Icon(icon, color: Colors.white, size: 35),
                  Container(
                    width: 1,
                    height: 38,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    color: const Color(0x80FFFFFF),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        fit(label, white),
                        fit(title, heavy(18, color: Colors.white)),
                        if (note.isNotEmpty) fit(note, white),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Wave extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..moveTo(size.width - 200, size.height)
      ..cubicTo(
        size.width - 130,
        size.height * 0.84,
        size.width - 90,
        size.height * 0.45,
        size.width - 60,
        0,
      )
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close(),
    Paint()..color = const Color(0x1AFFFFFF),
  );

  @override
  bool shouldRepaint(_Wave old) => false;
}

/// 알약 모양 버튼. 파란 칸 위에서는 흰색을 씁니다.
class Pill extends StatelessWidget {
  const Pill(
    this.label,
    this.onTap, {
    super.key,
    this.icon,
    this.white = false,
  });
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool white;

  @override
  Widget build(BuildContext context) => Material(
    color: white ? Colors.white : const Color(0xFFE2ECFF),
    shape: const StadiumBorder(),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: blueDark),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              style: heavy(14, color: blueDark).copyWith(height: 1.2),
            ),
          ],
        ),
      ),
    ),
  );
}

class ToneCircle extends StatelessWidget {
  const ToneCircle(
    this.tone, {
    super.key,
    this.icon,
    this.text,
    this.size = 46,
  });
  final Tone tone;
  final IconData? icon;
  final String? text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(4),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: tone.$2, shape: BoxShape.circle),
    child: icon != null
        ? Icon(icon, color: tone.$1, size: size * 0.6)
        : fit(text ?? '', heavy(14.5, color: tone.$1), align: Alignment.center),
  );
}

const chevron = Icon(Icons.chevron_right, size: 22, color: Color(0xFF53617E));
const _down = Icon(
  Icons.keyboard_arrow_down,
  size: 22,
  color: Color(0xFF53617E),
);

/// 기록 화면의 틀: 제목, 차 이름, 그 아래 내용
class RecordPage extends StatelessWidget {
  const RecordPage({
    super.key,
    required this.title,
    required this.car,
    required this.child,
  });
  final String title;
  final Map<String, dynamic> car;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Backdrop(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 18, 2),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '뒤로',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.arrow_back, color: deep),
                  ),
                  Text(title, style: heavy(22)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      '${car['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: small.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

/// '새 기록 | 지난 내역' 전환 버튼
class Switcher extends StatelessWidget {
  const Switcher(this.labels, this.index, this.onPick, {super.key});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(12, 2, 12, 0),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: const Color(0xFFDFE8FA),
      borderRadius: BorderRadius.circular(26),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: i == index,
              button: true,
              child: Material(
                color: i == index ? Colors.white : Colors.transparent,
                elevation: i == index ? 2 : 0,
                shadowColor: const Color(0x66284696),
                borderRadius: BorderRadius.circular(22),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onPick(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      labels[i],
                      textAlign: TextAlign.center,
                      style: heavy(15.5, color: i == index ? blueDark : sub),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// 입력 내용과 아래에 늘 보이는 저장 버튼
Widget recordForm(List<Widget> children, VoidCallback onSave) => Column(
  children: [
    Expanded(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        children: [
          for (final w in children)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: w),
        ],
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: blueGradient,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onSave,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              alignment: Alignment.center,
              child: Text('저장', style: heavy(18, color: Colors.white)),
            ),
          ),
        ),
      ),
    ),
  ],
);

/// 줄 사이에 가는 선을 넣은 흰 칸
Widget rows(List<Widget> children) => SoftCard(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: Column(
    children: [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) const Divider(height: 1, thickness: 1, color: hair),
        children[i],
      ],
    ],
  ),
);

const _label = TextStyle(fontSize: 15, color: sub, fontWeight: FontWeight.w500);
const _value = TextStyle(
  fontSize: 16.5,
  color: deep,
  fontWeight: FontWeight.w700,
);
const _hint = TextStyle(
  fontSize: 15,
  color: Color(0xFF5E6B87),
  fontWeight: FontWeight.w500,
);

/// 한 줄 입력: 왼쪽 이름, 오른쪽 값. 줄 어디를 눌러도 입력됩니다.
class InputRow extends StatefulWidget {
  const InputRow(
    this.label,
    this.controller, {
    super.key,
    this.unit = '',
    this.hint = '입력',
    this.kind = Kind.text,
    this.strong = false,
    this.onChanged,
    this.trailing,
  });
  final String label, unit, hint;
  final TextEditingController controller;
  final Kind kind;
  final bool strong;
  final ValueChanged<String>? onChanged;
  final Widget? trailing;
  @override
  State<InputRow> createState() => _InputRowState();
}

enum Kind { text, whole, decimal, memo }

TextInputType keyboardOf(Kind k) => switch (k) {
  Kind.whole => TextInputType.number,
  Kind.decimal => const TextInputType.numberWithOptions(decimal: true),
  Kind.memo => TextInputType.multiline,
  Kind.text => TextInputType.text,
};

class _InputRowState extends State<InputRow> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.strong ? heavy(19, color: blue) : _value;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focus.requestFocus,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            Text(widget.label, style: _label),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: focus,
                onChanged: widget.onChanged,
                textAlign: TextAlign.right,
                style: style,
                minLines: 1,
                maxLines: widget.kind == Kind.memo ? 4 : 1,
                keyboardType: keyboardOf(widget.kind),
                inputFormatters: widget.kind == Kind.whole
                    ? [CommaFormatter()]
                    : null,
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: _hint,
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            if (widget.unit.isNotEmpty)
              ListenableBuilder(
                listenable: widget.controller,
                builder: (_, __) => widget.controller.text.isEmpty
                    ? const SizedBox()
                    : Text(widget.unit, style: style),
              ),
            if (widget.trailing != null) widget.trailing!,
          ],
        ),
      ),
    );
  }
}

/// 눌러서 고르는 한 줄
Widget pickRow(String label, String value, VoidCallback onTap) => InkWell(
  onTap: onTap,
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 44),
    child: Row(
      children: [
        Text(label, style: _label),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: _value,
          ),
        ),
        const SizedBox(width: 2),
        _down,
      ],
    ),
  ),
);

Widget dateRow(
  BuildContext context,
  String label,
  DateTime value,
  ValueChanged<DateTime> onPick,
) => pickRow(label, dot(value), () async {
  final d = await showDatePicker(
    context: context,
    initialDate: value,
    firstDate: DateTime(2000),
    lastDate: DateTime(2101),
  );
  if (d != null) onPick(d);
});

Widget downButton(String tooltip, VoidCallback onTap) => Tooltip(
  message: tooltip,
  child: InkResponse(
    onTap: onTap,
    radius: 22,
    child: const Padding(
      padding: EdgeInsets.only(left: 6, top: 10, bottom: 10),
      child: _down,
    ),
  ),
);

/// 화면에서 가장 중요한 값 한 칸
Widget heroCard(
  Tone tone,
  IconData icon,
  String label,
  Widget value, {
  VoidCallback? onTap,
  bool pick = true,
}) => SoftCard(
  onTap: onTap,
  padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
  child: Row(
    children: [
      ToneCircle(tone, icon: icon),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: small),
            value,
          ],
        ),
      ),
      if (onTap != null && pick) _down,
    ],
  ),
);

/// 아래에서 올라오는 목록에서 하나 고르기
Future<String?> pickOne(
  BuildContext context,
  String title,
  List<String> items, {
  String? selected,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  constraints: BoxConstraints(
    maxHeight: MediaQuery.sizeOf(context).height * 0.75,
  ),
  builder: (c) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Text(title, style: heavy(19)),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final t in items)
                ListTile(
                  title: Text(
                    t,
                    style: _value.copyWith(color: t == selected ? blue : deep),
                  ),
                  trailing: t == selected
                      ? const Icon(Icons.check, color: blue)
                      : null,
                  onTap: () => Navigator.pop(c, t),
                ),
            ],
          ),
        ),
      ],
    ),
  ),
);

/// 2027.01.01
String dot(DateTime d) =>
    '${d.year}.${'${d.month}'.padLeft(2, '0')}.${'${d.day}'.padLeft(2, '0')}';

/// 숫자에 쉼표. 숫자가 아니면 빈 글자.
String grouped(Object? v) {
  final n = num.tryParse('$v'.replaceAll(',', '').trim());
  return n == null ? '' : comma.format(n);
}

/// 입력하는 동안 쉼표를 넣습니다. 커서는 오른쪽 숫자 개수를 지킵니다.
class CommaFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return TextEditingValue.empty;
    final cut = digits.length > 12 ? digits.substring(0, 12) : digits;
    final text = comma.format(int.parse(cut));
    final end = newValue.selection.end.clamp(0, newValue.text.length);
    var right = newValue.text
        .substring(end)
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;
    var at = text.length;
    while (at > 0 && right > 0) {
      at--;
      if (text[at] != ',') right--;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}
