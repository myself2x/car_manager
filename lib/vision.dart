import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// 사진을 읽는 AI 회사. 등록한 키로 어느 것이든 하나만 있어도 됩니다.
enum Ai {
  gemini('제미나이', '구글', 'https://aistudio.google.com/apikey'),
  groq('그로크', 'Groq', 'https://console.groq.com/keys');

  const Ai(this.label, this.company, this.keyPage);
  final String label, company, keyPage;
}

const _gemini = 'https://generativelanguage.googleapis.com/v1beta/models';
const _groq = 'https://api.groq.com/openai/v1';

/// 키가 맞는지 목록 조회로 확인합니다.
Future<int> checkKey(Ai ai, String key, http.Client client) async =>
    (await client
            .get(Uri.parse(ai == Ai.gemini ? _gemini : '$_groq/models'),
                headers: _auth(ai, key))
            .timeout(const Duration(seconds: 20)))
        .statusCode;

Map<String, String> _auth(Ai ai, String key) => ai == Ai.gemini
    ? {'x-goog-api-key': key}
    : {'Authorization': 'Bearer $key'};

class VisionResult {
  VisionResult(this.data, {this.busy = false, this.error = ''});
  final Map<String, dynamic>? data;

  /// 잠시 뒤 다시 하면 될 수 있는 실패
  final bool busy;
  final String error;
}

class _Failure implements Exception {
  _Failure(this.message, {this.busy = false, this.keyProblem = false});
  final String message;
  final bool busy, keyProblem;
}

bool _empty(Object? v) =>
    v == null || '$v'.trim().isEmpty || '$v' == '0' || (v is List && v.isEmpty);

/// 답에서 JSON만 골라냅니다. 앞뒤에 말을 붙이거나 목록으로 답해도 읽습니다.
Map<String, dynamic>? parseJson(String text) {
  Object? v;
  try {
    v = jsonDecode(text.trim());
  } on FormatException {
    final a = text.indexOf('{'), b = text.lastIndexOf('}');
    if (a < 0 || b < a) return null;
    try {
      v = jsonDecode(text.substring(a, b + 1));
    } on FormatException {
      return null;
    }
  }
  if (v is List) v = v.whereType<Map>().firstOrNull;
  return v is Map ? Map<String, dynamic>.from(v) : null;
}

/// 사진을 읽습니다. 제미나이부터 시작해 실패하면 바로, [slow] 안에 답이 없으면
/// 기다리면서 다음 AI에도 함께 물어보고 먼저 온 답을 씁니다.
/// [need] 항목이 비어 있으면 다음 AI의 답으로 채웁니다.
Future<VisionResult> readPhoto({
  required Uint8List bytes,
  required String prompt,
  required Map<Ai, String> keys,
  required http.Client client,
  List<String> need = const [],
  Duration slow = const Duration(seconds: 8),
  Duration limit = const Duration(seconds: 45),
}) async {
  final ask = '$prompt 사진에 없거나 확실하지 않은 값은 null. JSON만 답하세요.';
  final mime = bytes[0] == 0x89 ? 'image/png' : 'image/jpeg';
  final image = base64Encode(bytes);

  Future<String> gemini(String model) async {
    final r = await client.post(Uri.parse('$_gemini/$model:generateContent'),
        headers: {
          'Content-Type': 'application/json',
          ..._auth(Ai.gemini, keys[Ai.gemini]!)
        },
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': ask},
                {
                  'inline_data': {'mime_type': mime, 'data': image}
                }
              ]
            }
          ],
          'generationConfig': {
            'responseMimeType': 'application/json',
            'thinkingConfig': {'thinkingLevel': 'low'}
          }
        }));
    _check(Ai.gemini, r);
    final parts = jsonDecode(utf8.decode(r.bodyBytes))['candidates'][0]
        ['content']['parts'] as List;
    return [
      for (final p in parts)
        if (p['thought'] != true && p['text'] != null) p['text']
    ].join();
  }

  Future<String> groq(String model) async {
    final r = await client.post(Uri.parse('$_groq/chat/completions'),
        headers: {
          'Content-Type': 'application/json',
          ..._auth(Ai.groq, keys[Ai.groq]!)
        },
        body: jsonEncode({
          'model': model,
          'messages': [
            {
              'role': 'user',
              'content': [
                {'type': 'text', 'text': ask},
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:$mime;base64,$image'}
                }
              ]
            }
          ],
          'temperature': 0,
          'max_completion_tokens': 2048,
          'reasoning_effort': 'none',
          'response_format': {'type': 'json_object'}
        }));
    _check(Ai.groq, r);
    return jsonDecode(utf8.decode(r.bodyBytes))['choices'][0]['message']
        ['content'] as String;
  }

  final hasGemini = keys[Ai.gemini] != null;
  final jobs = <Future<String> Function()>[
    if (hasGemini) () => gemini('gemini-3.8-flash'),
    if (keys[Ai.groq] != null) () => groq('qwen/qwen3.8-27b'),
    if (hasGemini) () => gemini('gemini-3.5-flash-lite'),
    if (hasGemini) () => gemini('gemini-3.1-flash-lite'),
  ];

  final done = Completer<VisionResult>();
  final failures = <_Failure>[];
  Map<String, dynamic>? best;
  var next = 0, running = 0;
  Timer? hedge;

  void finish() {
    if (done.isCompleted) return;
    if (best != null) return done.complete(VisionResult(best));
    final key = failures.where((f) => f.keyProblem).firstOrNull;
    final busy = failures.where((f) => f.busy).firstOrNull;
    final first = key ?? busy ?? failures.firstOrNull;
    done.complete(VisionResult(null,
        busy: first == null || busy != null,
        error: first?.message ?? 'AI 답이 너무 늦습니다.'));
  }

  void start() {
    hedge?.cancel();
    if (done.isCompleted) return;
    if (next >= jobs.length) {
      if (running == 0) finish();
      return;
    }
    final job = jobs[next++];
    running++;
    hedge = Timer(slow, start);
    job().then((text) {
      final data = parseJson(text);
      if (data == null) throw _Failure('사진을 읽지 못했습니다. 직접 입력해 주세요.');
      best = {
        ...data,
        // 먼저 읽은 값이 있으면 그대로 두고 빈 칸만 채웁니다.
        for (final e in (best ?? const <String, dynamic>{}).entries)
          if (!_empty(e.value)) e.key: e.value,
      };
      final enough = need.every((k) => !_empty(best![k]));
      // 일부라도 읽었으면 나머지를 오래 기다리지 않습니다.
      if (!enough) Timer(slow, finish);
      return enough;
    }).catchError((Object e) {
      failures.add(e is _Failure
          ? e
          : e is http.ClientException
              ? _Failure('인터넷 연결을 확인해 주세요.')
              : _Failure('사진을 읽지 못했습니다. 직접 입력해 주세요.'));
      return false;
    }).then((enough) {
      running--;
      enough ? finish() : start();
    });
  }

  final end = Timer(limit, finish);
  start();
  final result = await done.future;
  end.cancel();
  hedge?.cancel();
  return result;
}

void _check(Ai ai, http.Response r) {
  final c = r.statusCode;
  if (c == 200) return;
  final wrongKey = c == 401 ||
      c == 403 ||
      (c == 400 && r.body.contains('API_KEY_INVALID'));
  if (wrongKey) {
    throw _Failure('${ai.label} 키가 거부되었습니다 ($c). 설정의 AI 연결에서 확인해 주세요.',
        keyProblem: true);
  }
  throw _Failure('${ai.label} 연결 오류 ($c)', busy: c == 429 || c >= 500);
}
