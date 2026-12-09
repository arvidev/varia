import 'dart:io';

import 'package:args/command_runner.dart';

import '../project.dart';

abstract class VariaCommand extends Command<int> {
  StringSink get out => (runner as VariaRunner).out;
  String get root => (runner as VariaRunner).root;
  bool get color => (runner as VariaRunner).color;

  VariaProject loadProject() => VariaProject.load(root);

  String _wrap(String code, String text) =>
      color ? '\x1B[${code}m$text\x1B[0m' : text;
  String bold(String t) => _wrap('1', t);
  String dim(String t) => _wrap('2', t);
  String red(String t) => _wrap('31', t);
  String green(String t) => _wrap('32', t);
  String yellow(String t) => _wrap('33', t);
  String cyan(String t) => _wrap('36', t);
}

class VariaRunner extends CommandRunner<int> {
  VariaRunner({StringSink? out, String? root, bool? color})
      : out = out ?? stdout,
        root = root ?? Directory.current.path,
        color = color ?? (out == null && stdout.supportsAnsiEscapes),
        super('varia',
            'Toggleable feature variants: change by addition, not replacement.');

  final StringSink out;
  final String root;
  final bool color;
}
