import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/src/cli/preview_session.dart';

void main() {
  test('A session refuses a directory without a Flutter package', () async {
    final dir = await Directory.systemTemp.createTemp('fwp-empty-');
    addTearDown(() => dir.delete(recursive: true));
    final session = PreviewSession(dir);
    await expectLater(session.watch(), throwsStateError);
    await session.dispose();
    expect(dir.listSync(), isEmpty);
  });

  test(
    'A running CLI serializes saves and recovers from analyzer errors without altering the app',
    () async {
      final dir = await Directory.systemTemp.createTemp('fwp-watch-');
      addTearDown(() => dir.delete(recursive: true));
      final config = File('.dart_tool/package_config.json').absolute;
      final sdk = jsonDecode(await config.readAsString())['flutterRoot'];
      final dart = File.fromUri(Uri.parse('$sdk/bin/cache/dart-sdk/bin/dart'))
          .path;
      File local(String path) => File.fromUri(dir.uri.resolve(path));

      await local('.dart_tool/package_config.json').parent.create();
      await config.copy(local('.dart_tool/package_config.json').path);
      await local('lib/buttons.dart').parent.create();
      const manifest = 'name: fwp\nenvironment:\n  sdk: ^3.13.0\n';
      await local('pubspec.yaml').writeAsString(manifest);
      await local('.widget_preview/lib/main.dart').parent
          .create(recursive: true);
      await local('.widget_preview/lib/main.dart').writeAsString('untouched');
      const original = '''
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

@Preview(name: 'First')
Widget button() => const Text('One');
''';
      final source = local('lib/buttons.dart');
      await source.writeAsString(original);
      // Stand in for the browser process only. The CLI, LSP and file watcher
      // all run as in a normal session.
      final fake = local('flutter');
      await fake.writeAsString('''#!/bin/sh
exec "$dart" daemon.dart "\$@"
''');
      await Process.run('chmod', ['+x', fake.path]);
      await local('daemon.dart').writeAsString(r'''
import 'dart:convert';
import 'dart:io';
Future<void> main(List<String> args) async {
  if (args.first == 'pub') return;
  File('args').writeAsStringSync(args.join(' '));
  print('[{"event":"app.start","params":{"appId":"demo"}}]');
  final firstRun = !File('requests').existsSync();
  if (firstRun) {
    print('[{"event":"app.debugPort","params":{"appId":"demo","wsUri":"ws://127.0.0.1:5001/session=/ws"}}]');
  }
  print('[{"event":"app.started","params":{"appId":"demo"}}]');
  if (firstRun) {
    print('[{"event":"app.devTools","params":{"appId":"demo","uri":"http://127.0.0.1:5001/session=/devtools/?uri=old"}}]');
  }
  var connections = 0;
  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final request = jsonDecode(line).single;
    if (request['params']['appId'] != 'demo') exit(2);
    File('requests').writeAsStringSync('$line\n', mode: FileMode.append);
    if (request['method'] == 'app.callServiceExtension') {
      if (request['params']['methodName'] == 'setFlag') {
        print(jsonEncode([{'id': request['id'], 'result': {'type': 'Success'}}]));
        continue;
      }
      connections++;
      if (connections == 1) {
        print(jsonEncode([{'id': request['id'], 'error': 'method not available'}]));
      } else {
        print(jsonEncode([{'id': request['id'], 'result': {'type': 'Success'}}]));
        if (connections == 2) {
          print('[{"event":"app.log","params":{"log":"FWP: request inspector connection"}}]');
        } else {
          print('[{"event":"app.log","params":{"log":"Inspector connected"}}]');
        }
      }
      continue;
    }
    final reject = File('reject');
    final code = reject.existsSync() ? 1 : 0;
    if (code == 1) reject.deleteSync();
    print(jsonEncode([{'id': request['id'], 'result': {'code': code}}]));
    if (request['method'] == 'app.stop') exit(0);
  }
}
''');
      final process = await Process.start(
        dart,
        [
          '--packages=${config.path}',
          File('bin/fwp.dart').absolute.path,
          'watch',
        ],
        environment: {'PATH': '${dir.path}:${Platform.environment['PATH']}'},
        workingDirectory: dir.path,
      );
      addTearDown(() => process.kill());
      final out = StreamQueue(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      final err = StreamQueue(
        process.stderr.transform(utf8.decoder).transform(const LineSplitter()),
      );

      Future<void> waitFor(StreamQueue<String> stream, String message) async {
        while (await stream.hasNext) {
          if ((await stream.next).contains(message)) return;
        }
        fail('Process exited before $message');
      }

      await waitFor(out, 'FWP ready');
      await waitFor(out, 'Inspector connected');
      final args = await local('args').readAsString();
      expect(args, contains('run --machine'));
      expect(args, contains('-d chrome'));
      expect(args, contains('--web-hostname 127.0.0.1'));
      expect(args, contains('-t .dart_tool/fwp/main.dart'));
      final catalog = local('.dart_tool/fwp/main.dart');
      final initial = await catalog.readAsString();
      expect(initial, contains('button()'));
      expect(initial, isNot(contains('session=')));
      await source.writeAsString(original.replaceAll('One', 'Two'));
      await waitFor(out, 'Reloaded previews');
      expect(await catalog.readAsString(), initial);
      await source.writeAsString('$original\nclass Broken {\n');
      await waitFor(err, 'Waiting for changes');
      expect(await catalog.readAsString(), initial);
      const added =
          "$original\n@Preview(name: 'Second')\nWidget next() => const Text('Two');\n";
      // Rapid saves should only publish the final valid catalog.
      await source.writeAsString(added.replaceAll('next()', 'temporary()'));
      await source.writeAsString('$added\nclass Incomplete {\n');
      await source.writeAsString(added);
      await waitFor(out, 'Reloaded previews');
      final refreshed = await catalog.readAsString();
      expect(refreshed, contains('next()'));
      expect(refreshed, isNot(contains('temporary()')));
      await source.writeAsString(original);
      await waitFor(out, 'Reloaded previews');
      expect(await catalog.readAsString(), initial);
      await local('reject').create();
      await source.writeAsString(original.replaceAll('One', 'Three'));
      await waitFor(out, 'Restarted previews');
      await waitFor(out, 'Inspector connected');
      final updated = '${manifest}description: Updated\n';
      await local('pubspec.yaml').writeAsString(updated);
      await waitFor(out, 'FWP ready');
      process.kill(ProcessSignal.sigint);
      expect(await process.exitCode.timeout(const Duration(seconds: 15)), 0);
      final calls = (await local(
        'requests',
      ).readAsLines()).map((line) => jsonDecode(line).single);
      final connections = calls.where(
        (r) => r['params']['methodName'] == 'ext.fwp.setInspectorUri',
      );
      // Initial race with registration, automatic retry, user retry, new isolate.
      expect(connections, hasLength(4));
      for (final call in connections) {
        final params = call['params'];
        expect(params['methodName'], 'ext.fwp.setInspectorUri');
        final uri = Uri.parse(params['params']['uri']);
        expect(uri.path, '/session=/devtools/inspector');
        expect(uri.queryParameters['uri'], 'ws://127.0.0.1:5001/session=/ws');
        expect(uri.queryParameters['embedMode'], 'one');
      }
      final ordered = calls.toList();
      for (var i = 0; i < ordered.length; i++) {
        if (ordered[i]['method'] != 'app.restart') continue;
        final setup = ordered[i - 1];
        expect(setup['method'], 'app.callServiceExtension');
        expect(setup['params']['methodName'], 'setFlag');
        expect(setup['params']['params'], {
          'name': 'pause_isolates_on_start',
          'value': 'false',
        });
      }
      final lifecycle = calls.where(
        (r) => r['method'] != 'app.callServiceExtension',
      );
      expect(lifecycle.map((r) => r['method']), [
        'app.restart',
        'app.restart',
        'app.restart',
        'app.restart',
        'app.restart',
        'app.stop',
        'app.stop',
      ]);
      expect(lifecycle.first['params']['fullRestart'], isFalse);
      expect(lifecycle.elementAt(4)['params']['fullRestart'], isTrue);
      expect(await local('pubspec.yaml').readAsString(), updated);
      expect(await source.readAsString(), original.replaceAll('One', 'Three'));
      expect(
        await local('.widget_preview/lib/main.dart').readAsString(),
        'untouched',
      );
      expect(local('lib/main.dart').existsSync(), isFalse);
      expect(
        local('web').parent.listSync().where((e) => e.path.endsWith('/web')),
        isEmpty,
      );
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
