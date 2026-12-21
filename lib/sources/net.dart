// Utilidades compartidas por las fuentes online: peticiones HTTP y limpieza de textos.

import 'dart:convert';

import 'package:http/http.dart' as http;

final _client = http.Client();

/// Descarga una URL y la devuelve como JSON. Lanza un error si falla.
Future<dynamic> getJson(Uri url, {Duration timeout = const Duration(seconds: 20)}) async {
  final r = await _client.get(url, headers: {'User-Agent': 'PodCarp/1.0 (Android)'}).timeout(timeout);
  if (r.statusCode == 404) return null; // LibriVox responde 404 cuando no encuentra nada
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  return jsonDecode(utf8.decode(r.bodyBytes));
}

/// Descarga una URL como texto (HTML de listados de carpetas).
Future<String> getText(Uri url) async {
  final r = await _client.get(url, headers: {'User-Agent': 'PodCarp/1.0 (Android)'}).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
  return utf8.decode(r.bodyBytes, allowMalformed: true);
}

/// Quita las etiquetas HTML de una descripción y arregla espacios.
String stripHtml(String? s) {
  if (s == null) return '';
  return s
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// Algunos servicios devuelven un texto o una lista de textos: lo unifica en texto.
String asText(Object? v) {
  if (v == null) return '';
  if (v is List) return v.map((e) => e.toString()).join(', ');
  return v.toString();
}

/// Convierte «1234.5», «12:34» o «1:02:03» en una duración.
Duration? parseDuration(Object? v) {
  if (v == null) return null;
  if (v is num) return Duration(milliseconds: (v * 1000).round());
  final s = v.toString().trim();
  if (s.isEmpty) return null;
  if (s.contains(':')) {
    final parts = s.split(':').map((p) => double.tryParse(p) ?? 0).toList();
    double secs = 0;
    for (final p in parts) {
      secs = secs * 60 + p;
    }
    return Duration(milliseconds: (secs * 1000).round());
  }
  final d = double.tryParse(s);
  return d == null ? null : Duration(milliseconds: (d * 1000).round());
}

/// Las URLs antiguas usan http://; Android bloquea http, así que se pasan a https.
String https(String url) => url.startsWith('http://') ? 'https://${url.substring(7)}' : url;

/// Idiomas del filtro. La clave es el código que se guarda en Ajustes.
const languages = <String, String>{
  'es': 'Español',
  'en': 'Inglés',
  'fr': 'Francés',
  'de': 'Alemán',
  'it': 'Italiano',
  'pt': 'Portugués',
  'all': 'Todos',
};

/// Nombres con los que cada servicio escribe un idioma.
const languageNames = <String, List<String>>{
  'es': ['Spanish', 'spa', 'Español', 'es'],
  'en': ['English', 'eng', 'en'],
  'fr': ['French', 'fre', 'fra', 'Français', 'fr'],
  'de': ['German', 'ger', 'deu', 'Deutsch', 'de'],
  'it': ['Italian', 'ita', 'Italiano', 'it'],
  'pt': ['Portuguese', 'por', 'Português', 'pt'],
};

/// ¿El idioma [value] (tal como lo da el servicio) coincide con el código [code]?
bool languageMatches(String? value, String code) {
  if (code == 'all') return true;
  if (value == null || value.isEmpty) return false;
  // Palabras enteras: «Portuguese» contiene «es», pero no es español.
  final words = value.toLowerCase().split(RegExp(r'[^\p{L}]+', unicode: true)).toSet();
  return (languageNames[code] ?? const []).any((n) => words.contains(n.toLowerCase()));
}
