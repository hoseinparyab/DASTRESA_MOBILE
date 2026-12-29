import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final ws = await WebSocket.connect(args.first);
  var nextId = 0;
  final pending = <int, Completer<Map<String, dynamic>>>{};
  ws.listen((raw) {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;
    final id = msg['id'];
    if (id is int && pending.containsKey(id)) {
      pending.remove(id)!.complete(msg);
    }
  });
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final id = nextId++;
    final c = Completer<Map<String, dynamic>>();
    pending[id] = c;
    ws.add(jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params ?? const <String, dynamic>{},
    }));
    return c.future;
  }

  final vmResp = await call('getVM');
  final vms = (vmResp['result'] as Map<String, dynamic>)['isolates'] as List;
  stdout.writeln('isolates=${vms.length}');
  for (final ref in vms) {
    final id = ref['id'] as String;
    final isoResp = await call('getIsolate', {'isolateId': id});
    final iso = isoResp['result'] as Map<String, dynamic>;
    final pause = iso['pauseEvent'] as Map<String, dynamic>?;
    final exts = iso['extensionRPCs'] as List? ?? const [];
    stdout.writeln('isolate=$id name=${iso['name']} '
        'pause=${pause?['kind']} runnable=${iso['runnable']} '
        'livePorts=${iso['livePorts']} exts=${exts.length}');
    stdout.writeln('ext sample=${exts.where((e) => e.toString().contains('flutter')).take(8).toList()}');
    if (args.length > 1 && args[1].startsWith('eval:')) {
      final expr = args[1].substring(5);
      final libs = await call('getIsolate', {'isolateId': id});
      final libList = ((libs['result'] as Map<String, dynamic>)['libraries'] as List);
      Map<String, dynamic>? target;
      for (final lib in libList) {
        final uri = (lib as Map<String, dynamic>)['uri'] as String? ?? '';
        if (uri.contains('gestures/debug.dart') ||
            uri.contains('main.dart')) {
          stdout.writeln('lib ${lib['id']} $uri');
          target ??= lib.cast<String, dynamic>();
          if (uri.contains('gestures/debug.dart')) target = lib.cast<String, dynamic>();
        }
      }
      if (target != null) {
        final resp = await call('evaluate', {
          'isolateId': id,
          'targetId': target['id'],
          'expression': expr,
        });
        stdout.writeln(const JsonEncoder.withIndent(' ').convert(resp));
      }
    }
    if (args.length > 1 && args[1] == 'list') {
      for (final e in exts) {
        stdout.writeln(e);
      }
    }
    for (final arg in args.skip(1).where(
      (a) => a != 'list' && !a.startsWith('eval:'),
    )) {
      final ext = arg.contains('=') ? arg.split('=').first : arg;
      final params = arg.contains('=')
          ? {'isolateId': id, 'enabled': arg.split('=').last == 'true'}
          : {'isolateId': id};
      final resp = await call('ext.flutter.$ext', params);
      final text = const JsonEncoder.withIndent(' ').convert(resp);
      final result = resp['result'];
      if (result is Map && result['data'] is String) {
        File('tool/_dump_$ext.txt').writeAsStringSync(result['data'] as String);
        stdout.writeln('== $ext == written ${(result['data'] as String).length} chars');
      } else {
        stdout.writeln('== $ext ==');
        stdout.writeln(text.length > 3000 ? text.substring(0, 3000) : text);
      }
    }
  }
  await ws.close();
  exit(0);
}
