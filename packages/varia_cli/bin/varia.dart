import 'dart:io';

import 'package:varia_cli/varia_cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runVaria(args);
}
