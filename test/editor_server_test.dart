import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Editor socket, real Dart services and reconnect with a broken draft',
    () async {
      final temp = await Directory.systemTemp.createTemp('fwp-editor-');
      addTearDown(() => temp.delete(recursive: true));
      final root = Directory(await temp.resolveSymbolicLinks());
      File file(String name) => File.fromUri(root.uri.resolve(name));
      final config = File('.dart_tool/package_config.json').absolute;
      final packages = jsonDecode(await config.readAsString());
      final dart = File.fromUri(
        Uri.parse("${packages['flutterRoot']}/bin/cache/dart-sdk/bin/dart"),
      );
      await file('.dart_tool/package_config.json').parent.create();
      await config.copy(file('.dart_tool/package_config.json').path);
      await file('pubspec.yaml')
          .writeAsString("name: fwp\nenvironment:\n  sdk: ^3.13.0\n");
      final main = file('lib/app.dart');
      await main.parent.create();
      const source = """import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';
import 'child.dart';

@Preview()
Widget sample() => const Child();

final String label = '😀';
""";
      await main.writeAsString(source);
      final child = file('lib/child.dart');
      await child.writeAsString("""import 'package:flutter/widgets.dart';

class Child extends StatelessWidget {
  const Child({super.key});
  @override
  Widget build(BuildContext context) => const Text('A');
}
""");
      // Run in the CLI VM because flutter_tester cannot spawn language-server.
      await file('probe.dart').writeAsString(r"""
import 'dart:convert';
import 'dart:io';
import 'package:fwp/src/cli/editor_server.dart';
import 'package:fwp/src/cli/analysis_server.dart';
Future<void> main() async {
  final server=await EditorServer.start(Directory.current);
  final catalog=await AnalysisServer.start(Directory.current);
  try {
    print(jsonEncode(server.connect(Uri.parse('http://127.0.0.1:8080/'))));
    await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      if(line=='stop') break;
      await catalog.waitForAnalysis();
      final result=await catalog.getPreviews();
      print((result['previews'] as List).length);
    }
  } finally {
    await server.dispose();
    await catalog.dispose();
  }
}
""");
      final process = await Process.start(dart.path, [
        '--packages=${config.path}',
        file('probe.dart').path,
      ], workingDirectory: root.path);
      addTearDown(() => process.kill());
      final out = StreamQueue(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      process.stderr.listen(stderr.add);
      final connection = jsonDecode(await out.next);
      final uri = Uri.parse(connection['uri']);
      expect(uri.host, '127.0.0.1');
      final client = HttpClient();
      addTearDown(client.close);
      final response = await (await client.getUrl(uri)).close();
      final index = await response.transform(utf8.decoder).join();
      expect(index, contains('http://127.0.0.1:8080'));
      expect(index, isNot(contains(connection['token'])));
      expect(index, contains('/editor.js'));
      final endpoint = uri.replace(scheme: 'ws', path: '/ws').toString();
      Future<WebSocket> connect(String origin) =>
          WebSocket.connect(endpoint, headers: {'Origin': origin});
      await expectLater(
        connect('https://unrelated.example'),
        throwsA(isA<WebSocketException>()),
      );
      final denied = await connect(uri.origin)
        ..add('wrong');
      await denied.drain();
      expect(denied.closeCode, WebSocketStatus.policyViolation);
      var socket = await connect(uri.origin)
        ..add(connection['token']);
      var channel = StreamQueue(socket);
      int id = 0;
      Future<dynamic> request(
        String method, [
        Map<String, dynamic> args = const {},
      ]) async {
        socket.add(jsonEncode({'id': ++id, 'method': method, 'params': args}));
        while (true) {
          final msg = jsonDecode(await channel.next);
          if (msg['id'] != id) continue;
          if (msg['error'] != null) throw StateError(msg['error']);
          return msg['result'];
        }
      }

      final initial = await request('restore');
      expect(initial['legend']['tokenTypes'], contains('class'));
      final path = main.uri.toString();
      final doc = await request('open', {'uri': path});
      expect(doc['content'], source);
      expect(doc['readOnly'], false);
      Map<String, dynamic> position(int line, int col) => {
        'line': line,
        'character': col,
      };
      final base = {'uri': path, 'version': 1};
      final atChild = {...base, 'position': position(5, 27)};
      final def = await request('textDocument/definition', atChild);
      expect(def.single['uri'], child.uri.toString());
      final hover = await request('textDocument/hover', atChild);
      expect(hover['contents'].toString(), contains('Child'));
      final tokens = await request('textDocument/semanticTokens/full', base);
      expect(tokens['data'], isNotEmpty);
      for (final point in [position(5, 2), position(7, 8)]) {
        final result = await request('textDocument/definition', {
          ...base,
          'position': point,
        });
        final fileUri = result.first['uri'];
        final library = await request('open', {'uri': fileUri});
        expect(library['readOnly'], isTrue);
        await expectLater(
          request('change', {
            'uri': fileUri,
            'content': 'overwrite',
            'version': 2,
          }),
          throwsStateError,
        );
        await expectLater(request('save', {'uri': fileUri}), throwsStateError);
      }
      await expectLater(
        request('workspace/executeCommand', base),
        throwsStateError,
      );
      final actions = await request('textDocument/codeAction', {
        ...base,
        'range': {'start': position(5, 27), 'end': position(5, 27)},
      });
      final wrap = (actions as List).firstWhere(
        (a) => a['title'] == 'Wrap with Center',
      );
      await request('applyAction', {...base, 'id': wrap['id']});
      final wrapped = await request('open', {'uri': path});
      expect(wrapped['content'], contains('Center('));
      expect(await main.readAsString(), source);
      int version = wrapped['version'];
      Future<Map<String, dynamic>> complete(String prefix) async {
        final content = '${source}Widget next() => $prefix';
        await request('change', {
          'uri': path,
          'version': ++version,
          'content': content,
        });
        final results = await request('textDocument/completion', {
          'uri': path,
          'version': version,
          'context': {'triggerKind': 1},
          'position': position(8, content.split('\n').last.length),
        });
        return results;
      }

      final completions = await complete('ColoredBo');
      expect(
        (completions['items'] as List).any(
          (a) => a['label'].startsWith('ColoredBox'),
        ),
        isTrue,
      );
      final extra = await complete('Random');
      final random = (extra['items'] as List).firstWhere(
        (a) => a['label'].toString().startsWith('Random'),
      );
      final resolved = await request('completionItem/resolve', {
        'uri': path,
        'version': version,
        'item': random,
      });
      expect(resolved['additionalTextEdits'].toString(), contains('dart:math'));
      await request('change', {
        'uri': path,
        'version': ++version,
        'content': 'broken {',
      });
      await expectLater(
        request('textDocument/hover', atChild),
        throwsStateError,
      );
      process.stdin.writeln('catalog');
      expect(await out.next, '1');
      await socket.close();
      socket = await connect(uri.origin)
        ..add(connection['token']);
      channel = StreamQueue(socket);
      final restored = await request('restore');
      expect(restored['active'], path);
      expect(restored['documents'].first['content'], 'broken {');
      expect(restored['documents'].first['saved'], source);
      expect(restored['documents'], hasLength(3));
      await socket.close();
      process.stdin.writeln('stop');
      expect(await process.exitCode, 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
