import 'dart:io';

import 'package:path/path.dart' as p;

import '../auto_variant.dart';
import 'base.dart';

/// `varia flatten checkout v3`: a variant that extends another variant
/// (made by the auto variant) becomes a copy of it with its overrides, so
/// the older one can be deleted. The code does the same, so `varia check`
/// accepts it even when the variant is shipped.
class FlattenCommand extends VariaCommand {
  FlattenCommand() {
    argParser.addFlag('dry-run',
        negatable: false, help: 'Only print what would be done.');
  }

  @override
  String get name => 'flatten';

  @override
  String get description =>
      'Turn a variant that extends another variant into a standalone copy, '
      'so the older one can be deleted.';

  @override
  String get invocation => 'varia flatten <feature> <variant>';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 2) usageException('Pass <feature> <variant>.');
    final [featureId, id] = rest;
    final scan = loadProject().scan();
    final variants = scan.variantsOf(featureId);
    final variant = variants.where((v) => v.id == id).firstOrNull ??
        usageException('Unknown variant "$featureId@$id".');
    final parentClass = variant.parentClass;
    if (parentClass == null) {
      out.writeln(green('✓ $featureId@$id already extends the contract.'));
      return 0;
    }
    final parent = scan.variants.firstWhere((v) => v.className == parentClass);
    final flattened = flattenVariant(
      variant: variant,
      variantSource: File(p.join(root, variant.path)).readAsStringSync(),
      parent: parent,
      parentSource: File(p.join(root, parent.path)).readAsStringSync(),
    );
    final dryRun = argResults!['dry-run'] as bool;
    if (!dryRun) File(p.join(root, variant.path)).writeAsStringSync(flattened);
    out
      ..writeln('${dryRun ? 'would update' : green('updated')} ${variant.path}')
      ..writeln('$featureId@$id is now a copy of ${parent.id} with its '
          'overrides; ${parent.id} can go once nothing else uses it '
          '(varia cleanup).');
    if (parent.path.contains('/${parent.id}/')) {
      out.writeln(dim('Files of ${parent.id} it still imports stay shared; '
          'copy them with varia fork.'));
    }
    return 0;
  }
}
