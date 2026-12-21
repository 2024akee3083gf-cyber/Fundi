import 'dart:convert';
import 'package:http/http.dart' as http;

class Provider {
  final String id, name, base, kind;
  const Provider(this.id, this.name, this.base, [this.kind = 'openai']);

  Map<String, String> headers(String key) => {
        'content-type': 'application/json',
        if (kind == 'anthropic') ...{'x-api-key': key, 'anthropic-version': '2023-06-01'}
        else if (kind == 'gemini') 'x-goog-api-key': key
        else 'authorization': 'Bearer $key',
      };

  Future<Map<String, String>> models(String key) async {
    final q = kind == 'anthropic' ? '?limit=1000' : kind == 'gemini' ? '?pageSize=1000' : '';
    final r = await http.get(Uri.parse('$base/models$q'), headers: headers(key))
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw explain(r.statusCode, r.body);
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final List list = j[kind == 'gemini' ? 'models' : 'data'];
    return {
      for (final m in list)
        if (kind != 'gemini' || (m['supportedGenerationMethods'] as List).contains('generateContent'))
          (m['id'] ?? m['name']).toString().replaceFirst('models/', ''): describe(m)
    };
  }

  Stream<String> chat(String key, String model, List<Map<String, String>> msgs, http.Client c, Map usage, {double? temp, int? max}) async* {
    final url = switch (kind) {
      'anthropic' => '$base/messages',
      'gemini' => '$base/models/$model:streamGenerateContent?alt=sse',
      _ => '$base/chat/completions',
    };
    final Map<String, dynamic> body = switch (kind) {
      'anthropic' => {'model': model, 'max_tokens': max ?? 4096, if (temp != null) 'temperature': temp, 'stream': true, 'messages': msgs},
      'gemini' => {
          'generationConfig': {if (temp != null) 'temperature': temp, if (max != null) 'maxOutputTokens': max},
          'contents': [
            for (final m in msgs)
              {'role': m['role'] == 'user' ? 'user' : 'model', 'parts': [{'text': m['content']}]}
          ]
        },
      _ => {
          'model': model, 'stream': true, 'messages': msgs,
          if (temp != null) 'temperature': temp,
          if (max != null) id == 'openai' ? 'max_completion_tokens' : 'max_tokens': max,
          if (const ['openai', 'deepseek', 'groq', 'openrouter'].contains(id)) 'stream_options': {'include_usage': true},
        },
    };
    final req = http.Request('POST', Uri.parse(url))
      ..headers.addAll(headers(key))
      ..body = jsonEncode(body);
    final res = await c.send(req).timeout(const Duration(seconds: 90));
    if (res.statusCode != 200) throw explain(res.statusCode, await res.stream.bytesToString());
    final lines = res.stream
        .timeout(const Duration(seconds: 120))
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') break;
      final j = jsonDecode(data);
      if (j['error'] != null) throw 'Provider error: ${j['error']['message'] ?? j['error']}';
      final u = j['usage'] ?? j['message']?['usage'] ?? j['usageMetadata'];
      if (u != null) {
        final i = u['prompt_tokens'] ?? u['input_tokens'] ?? u['promptTokenCount'];
        final o = u['completion_tokens'] ?? u['output_tokens'] ?? u['candidatesTokenCount'];
        if (i != null) usage['in'] = i;
        if (o != null) usage['out'] = o;
      }
      String? t;
      if (kind == 'anthropic') {
        t = j['delta']?['text'];
      } else if (kind == 'gemini') {
        final parts = j['candidates']?[0]?['content']?['parts'] as List?;
        t = parts?.where((p) => p['thought'] != true).map((p) => p['text'] ?? '').join();
      } else if ((j['choices'] as List?)?.isNotEmpty ?? false) {
        t = j['choices'][0]['delta']?['content'];
      }
      if (t != null) yield t;
    }
  }
}

String explain(int code, String body) {
  final label = switch (code) {
    401 || 403 => 'Key rejected or no access',
    402 => 'Payment or credit required',
    404 => 'Model or endpoint not found',
    429 => 'Rate limit or quota reached',
    _ => 'Request failed',
  };
  return '$label ($code): ${body.length > 300 ? body.substring(0, 300) : body}';
}

final providers = <Provider>[
  Provider('anthropic', 'Anthropic', 'https://api.anthropic.com/v1', 'anthropic'),
  Provider('openai', 'OpenAI', 'https://api.openai.com/v1'),
  Provider('gemini', 'Google Gemini', 'https://generativelanguage.googleapis.com/v1beta', 'gemini'),
  Provider('deepseek', 'DeepSeek', 'https://api.deepseek.com'),
  Provider('zai', 'Z.ai', 'https://api.z.ai/api/paas/v4'),
  Provider('groq', 'Groq', 'https://api.groq.com/openai/v1'),
  Provider('openrouter', 'OpenRouter', 'https://openrouter.ai/api/v1'),
];

String describe(Map m) {
  final a = double.tryParse('${m['pricing']?['prompt']}'), b = double.tryParse('${m['pricing']?['completion']}');
  final cost = a == null || b == null || a < 0 || b < 0
      ? 'Pricing unknown'
      : a == 0 && b == 0 ? 'Free' : 'Paid: \$${(a * 1e6).toStringAsFixed(2)} in, \$${(b * 1e6).toStringAsFixed(2)} out per 1M';
  final ctx = m['context_length'] ?? m['context_window'] ?? m['inputTokenLimit'] ?? m['max_input_tokens'];
  final name = m['display_name'] ?? m['displayName'];
  return [if (name != null) name, cost, if (ctx != null) 'context $ctx'].join(' · ');
}
