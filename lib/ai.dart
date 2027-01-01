import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';
import 'vision.dart';

const _store = FlutterSecureStorage();

Future<Map<Ai, String>> readKeys() async {
  final keys = <Ai, String>{};
  for (final ai in Ai.values) {
    try {
      final k = await _store.read(key: ai.name);
      if (k != null) keys[ai] = k;
    } catch (_) {}
  }
  return keys;
}

Future<XFile?> takePhoto(BuildContext context) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
            title: const Text('카메라로 찍기'),
            onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(
            title: const Text('갤러리에서 선택'),
            onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ]),
    ),
  );
  if (source == null) return null;
  return ImagePicker()
      .pickImage(source: source, maxWidth: 1600, imageQuality: 85);
}

/// 계기판 사진에서 3~7자리 숫자 중 가장 긴 것을 읽습니다.
Future<String> readOdometer(String path) async {
  final reader = TextRecognizer(script: TextRecognitionScript.latin);
  var best = '';
  try {
    final r = await reader.processImage(InputImage.fromFilePath(path));
    for (final b in r.blocks) {
      for (final l in b.lines) {
        final d = l.text.replaceAll(RegExp(r'[^0-9]'), '');
        if (d.length >= 3 && d.length <= 7 && d.length > best.length) best = d;
      }
    }
  } catch (_) {
  } finally {
    await reader.close();
  }
  return best;
}

/// 사진을 골라 AI에 보내고 JSON 결과를 돌려줍니다. 실패하면 null.
/// [need]는 꼭 읽어야 하는 항목. 비어 있으면 다른 AI에도 물어봅니다.
Future<Map<String, dynamic>?> askPhoto(BuildContext context, String prompt,
    {List<String> need = const []}) async {
  var keys = await readKeys();
  if (!context.mounted) return null;
  if (keys.isEmpty) {
    await push(context, const KeyScreen());
    keys = await readKeys();
    if (keys.isEmpty || !context.mounted) return null;
  }
  final file = await takePhoto(context);
  if (file == null || !context.mounted) return null;

  while (true) {
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    VisionResult r;
    final client = http.Client();
    try {
      r = await readPhoto(
          bytes: await file.readAsBytes(),
          prompt: prompt,
          keys: keys,
          client: client,
          need: need);
    } catch (_) {
      r = VisionResult(null, error: '사진을 열지 못했습니다. 다시 골라 주세요.');
    } finally {
      client.close();
    }
    if (!context.mounted) return null;
    Navigator.of(context, rootNavigator: true).pop();
    if (r.data != null) return r.data;
    if (!r.busy) {
      toast(context, r.error);
      return null;
    }
    final again = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('AI가 지금 바빠요'),
        content: Text(
            '${r.error}\n\n찍은 사진은 그대로 있으니 다시 찍지 않아도 돼요. 무료 사용 한도를 넘은 경우라면 잠시 뒤에 해 주세요.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('직접 입력하기')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('같은 사진으로 다시 시도')),
        ],
      ),
    );
    if (again != true || !context.mounted) return null;
  }
}

// ---------------------------------------------------------------- 키 연결
class KeyScreen extends StatefulWidget {
  const KeyScreen({super.key});
  @override
  State<KeyScreen> createState() => _KeyScreenState();
}

class _KeyScreenState extends State<KeyScreen> {
  Map<Ai, String> keys = {};
  Ai? busy;

  @override
  void initState() {
    super.initState();
    readKeys().then((k) {
      if (mounted) setState(() => keys = k);
    });
  }

  Future<void> paste(Ai ai) async {
    final text =
        (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.length < 20 || text.contains(RegExp(r'\s'))) {
      toast(context, '먼저 API 키를 복사해 주세요.');
      return;
    }
    // 다른 회사에 키를 보내지 않도록 먼저 구분합니다. 그로크 키는 gsk_로 시작합니다.
    final right = text.startsWith('gsk_') ? Ai.groq : Ai.gemini;
    if (right != ai) {
      toast(context,
          ai == Ai.groq ? '그로크 키는 gsk_로 시작합니다. 다시 복사해 주세요.' : '그로크 키입니다. 아래 그로크 칸에 붙여넣어 주세요.');
      return;
    }
    setState(() => busy = ai);
    var message = '${ai.label}에 연결하지 못했습니다. 인터넷을 확인해 주세요.';
    final client = http.Client();
    try {
      final code = await checkKey(ai, text, client);
      if (code == 200) {
        await _store.write(key: ai.name, value: text);
        keys = {...keys, ai: text};
        message = '${ai.label}를 연결했습니다.';
      } else {
        message = '키가 거부되었습니다 ($code). 다시 복사해 주세요.';
      }
    } catch (_) {
    } finally {
      client.close();
    }
    if (!mounted) return;
    setState(() => busy = null);
    toast(context, message);
  }

  Future<void> remove(Ai ai) async {
    if (!await confirm(context, '${ai.label} 키를 지울까요?')) return;
    await _store.delete(key: ai.name);
    if (mounted) setState(() => keys = {...keys}..remove(ai));
  }

  Widget card(Ai ai, String how, String privacy) {
    final key = keys[ai];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.all(16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text('${ai.label} (${ai.company})',
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800))),
            Text(
                key == null
                    ? '연결 안 됨'
                    : '연결됨 ••••${key.substring(key.length - 4)}',
                style: TextStyle(
                    color: key == null ? muted : accent,
                    fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 8),
          Text(how, style: const TextStyle(height: 1.5)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: OutlinedButton(
                    onPressed: () => launchUrl(Uri.parse(ai.keyPage),
                        mode: LaunchMode.externalApplication),
                    child: const Text('키 발급받기'))),
            const SizedBox(width: 8),
            Expanded(
                child: FilledButton(
                    onPressed: busy != null ? null : () => paste(ai),
                    child: Text(busy == ai ? '확인 중' : '붙여넣기'))),
          ]),
          if (key != null)
            TextButton(
                onPressed: () => remove(ai), child: const Text('키 지우기')),
          const SizedBox(height: 6),
          Text(privacy, style: const TextStyle(color: muted, fontSize: 13)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('AI 연결')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text(
              '둘 중 하나만 연결해도 됩니다. 둘 다 연결하면 제미나이가 먼저 읽고, 느리거나 못 읽으면 그로크가 이어서 읽습니다.',
              style: TextStyle(height: 1.5)),
          const SizedBox(height: 12),
          card(
              Ai.gemini,
              '1. 키 발급받기를 눌러 구글 계정으로 로그인합니다. (만 18세 이상)\n'
                  '2. 약관에 동의하고 Create API key를 누릅니다.\n'
                  '3. 키를 복사하고 돌아와 붙여넣기를 누릅니다.',
              '무료 등급에서는 보낸 사진이 구글의 제품 개선에 쓰이고 사람이 검토할 수 있습니다.'),
          card(
              Ai.groq,
              '1. 키 발급받기를 눌러 로그인합니다.\n'
                  '2. Create API Key를 누르고 이름은 아무거나 적습니다.\n'
                  '3. 키를 복사하고 돌아와 붙여넣기를 누릅니다.',
              '보낸 사진은 기본적으로 보관하지 않지만, 오류나 악용을 확인하려고 최대 30일 남을 수 있습니다.'),
          const Text(
              '키는 비밀번호처럼 남에게 보내지 마세요. 사진을 찍을 때 내 이름, 주민등록번호, 카드번호는 가려 주세요.',
              style: TextStyle(color: muted)),
        ]),
      );
}

// ---------------------------------------------------------------- 경고등
// id: [이름, 긴급도(0 바로 정차, 1 빨리 점검, 2 안내), 할 일]
const lights = <String, List<Object>>{
  'oil': ['엔진오일 압력', 0, '안전한 곳에 세우고 시동을 끄세요. 그대로 달리면 엔진이 손상될 수 있습니다.'],
  'coolant': ['냉각수 온도', 0, '정차 후 식히세요. 뜨거울 때 냉각수 뚜껑을 열지 마세요.'],
  'brake': ['브레이크', 0, '주차 브레이크가 풀렸는지 확인하고, 풀었는데도 켜져 있으면 운행하지 말고 견인을 부르세요.'],
  'battery': ['배터리 충전', 0, '안전한 곳에 세우고 긴급출동을 부르세요. 곧 시동이 꺼질 수 있습니다.'],
  'steering': ['조향장치', 0, '핸들이 무거워질 수 있습니다. 안전한 곳에 세우고 점검을 받으세요.'],
  'ev': ['전기차 구동장치', 0, '안전한 곳에 세우고 제조사 긴급출동에 연락하세요.'],
  'engine': ['엔진 점검', 1, '빨리 정비소에 가세요. 깜빡이거나 차가 심하게 떨리면 바로 정차하세요.'],
  'airbag': ['에어백', 1, '사고 때 에어백이 작동하지 않을 수 있으니 빨리 점검받으세요.'],
  'abs': ['ABS', 1, '급제동 때 바퀴가 잠길 수 있습니다. 감속 운전하고 점검받으세요.'],
  'tpms': ['타이어 공기압', 1, '안전한 곳에서 타이어를 확인하고 공기압을 맞추세요.'],
  'fuel': ['연료 또는 배터리 부족', 2, '가까운 주유소나 충전소로 가세요.'],
};

class WarningScreen extends StatelessWidget {
  const WarningScreen({super.key});

  void show(BuildContext context, String id) {
    final l = lights[id];
    final level = l == null ? 1 : l[1] as int;
    const labels = ['바로 정차', '빨리 점검', '안내 표시'];
    const colors = [Color(0xFFC81E1E), amber, accent];
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l == null ? '확실하지 않습니다' : '${l[0]}: ${labels[level]}',
            style: TextStyle(color: colors[level])),
        content: Text(l == null
            ? '차량 설명서를 확인하거나 정비소에 문의하세요. 빨간색이면 안전한 곳에 정차하세요.'
            : '${l[2]}\n\n참고용 안내입니다. 차량 설명서가 우선합니다.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('닫기'))
        ],
      ),
    );
  }

  Future<void> scan(BuildContext context) async {
    final r = await askPhoto(
        context,
        '자동차 계기판에 켜진 경고등 중 가장 위험한 하나를 고르세요. '
        '{"id": "${lights.keys.join('|')}|unknown"} 형식. '
        '목록: ${lights.entries.map((e) => '${e.key}=${e.value[0]}').join(', ')}.',
        need: ['id']);
    if (r != null && context.mounted) show(context, '${r['id']}');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('경고등 확인')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('안전한 곳에 정차한 뒤 촬영하세요. 빨간 경고등이면 먼저 정차하세요.'),
          const SizedBox(height: 12),
          FilledButton.icon(
              onPressed: () => scan(context),
              icon: const Icon(Icons.camera_alt),
              label: const Text('계기판 촬영')),
          const Padding(
              padding: EdgeInsets.only(top: 16, bottom: 4),
              child: Text('목록에서 고르기 (인터넷 없이 가능)')),
          for (final e in lights.entries)
            ListTile(
                title: Text('${e.value[0]}'),
                onTap: () => show(context, e.key)),
        ]),
      );
}
