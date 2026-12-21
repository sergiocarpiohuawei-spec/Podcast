// Actualizaciones, igual que en CarpioTV: la app lee version.json del repositorio
// de GitHub y, si hay una versión nueva, descarga el APK de su procesador
// (apk/PodCarp-arm64.apk o apk/PodCarp-arm.apk) y lo instala. apk/PodCarp.apk es el
// completo: sirve para instalar la primera vez y para las versiones 0.3 y anteriores.

import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const _base = 'https://raw.githubusercontent.com/sergiocarpiohuawei-spec/podcast/main';
const _channel = MethodChannel('es.podcarp.app/update');

class UpdateInfo {
  UpdateInfo(this.versionCode, this.versionName, this.notes);
  final int versionCode;
  final String versionName;

  /// Novedades de todas las versiones posteriores a la instalada, la más nueva primero.
  final String notes;
}

/// APK adecuado al procesador del móvil: casi todos son de 64 bits (arm64).
String apkForThisPhone() =>
    Abi.current() == Abi.androidArm ? 'PodCarp-arm.apk' : 'PodCarp-arm64.apk';

class Updater {
  int currentCode = 0;
  String currentName = '';

  Future<void> init() async {
    final info = await PackageInfo.fromPlatform();
    currentCode = int.tryParse(info.buildNumber) ?? 0;
    currentName = info.version;
  }

  /// Lee version.json. Devuelve la información aunque no sea más nueva.
  Future<UpdateInfo> check() async {
    final r = await http
        .get(Uri.parse('$_base/version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    final history = (j['history'] as List? ?? []).cast<Map>()
        .where((h) => (h['code'] as int? ?? 0) > currentCode)
        .toList()
      ..sort((a, b) => (b['code'] as int).compareTo(a['code'] as int));
    final acc = history.map((h) => '• v${h['name']}: ${h['notes']}').join('\n');
    return UpdateInfo(j['versionCode'] as int, j['versionName'] as String, acc.isEmpty ? (j['notes'] ?? '').toString() : acc);
  }

  /// Descarga el APK (con progreso 0..1) y abre el instalador de Android.
  Future<void> downloadAndInstall(void Function(double) progress) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    await dir.create(recursive: true);
    final file = File('${dir.path}/PodCarp.apk');
    // Se baja solo la versión para el procesador de este móvil (la mitad de tamaño).
    // Si no estuviera, la completa, que vale para todos.
    final client = http.Client();
    var res = await client.send(http.Request('GET', Uri.parse('$_base/apk/${apkForThisPhone()}')));
    if (res.statusCode != 200) {
      await res.stream.drain<void>();
      res = await client.send(http.Request('GET', Uri.parse('$_base/apk/PodCarp.apk')));
    }
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = file.openWrite();
    await for (final chunk in res.stream.timeout(const Duration(seconds: 40))) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) progress(got / total);
    }
    await sink.close();
    client.close();
    if (total > 0 && got < total) throw Exception('Descarga incompleta');
    await _channel.invokeMethod('installApk', {'path': file.path});
  }
}
