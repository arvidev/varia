import 'package:build/build.dart';

import 'src/registry_builder.dart';

/// Entry point used by build_runner (see build.yaml).
Builder variaRegistryBuilder(BuilderOptions options) => VariaRegistryBuilder(
      releaseFilter: options.config['release_filter'] as bool? ?? true,
    );
