/// build_runner generator for Varia.
///
/// You don't import this library: add `varia_generator` to
/// `dev_dependencies` and run `dart run build_runner build`. It writes
/// `lib/varia.g.dart` with `variaFeatures`, the list of every `@Feature` and
/// `@Variant` in the package.
library;

export 'builder.dart' show variaRegistryBuilder;
export 'src/registry_builder.dart' show VariaRegistryBuilder, sourcesDigest;
