import 'dart:io';

import 'package:fwp/src/cli/preview_session.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1 || args.single != 'watch') {
    final help = args.length == 1 && ['--help', '-h'].contains(args.single);
    (help ? stdout : stderr).writeln('Usage: dart run fwp watch');
    if (!help) exitCode = 64;
    return;
  }
  final session = PreviewSession(Directory.current);
  try {
    exitCode = await session.watch();
  } catch (error) {
    stderr.writeln('FWP: $error');
    exitCode = 1;
  } finally {
    await session.dispose();
  }
}
