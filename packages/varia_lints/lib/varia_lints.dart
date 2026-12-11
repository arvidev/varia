/// Analyzer plugin for Varia.
///
/// Enable it in the root `analysis_options.yaml` of your app:
///
/// ```yaml
/// plugins:
///   varia_lints: ^0.0.6
/// ```
///
/// The analysis server loads `package:varia_lints/main.dart`; this library
/// only exposes the rules for reuse and testing.
library;

export 'main.dart' show VariaPlugin;
export 'src/direct_variant_use.dart' show DirectVariantUse;
export 'src/fixes.dart' show AskVaria, UseExtends;
export 'src/prefer_extends.dart' show PreferExtends;
export 'src/raw_flag_read.dart' show RawFlagRead;
export 'src/variant_import.dart' show VariantImport;
