import 'package:mcp_dart/mcp_dart.dart' as mcp;

/// The definition of a tool of `varia mcp`: what `tools/list` answers.
final class Tool {
  /// A tool [name] with its [description], [inputSchema] and [annotations].
  const Tool({
    required this.name,
    required this.description,
    required this.inputSchema,
    this.annotations = const ToolAnnotations(),
  });

  /// The name the agent calls.
  final String name;

  /// What the tool does, for the agent.
  final String description;

  /// The JSON Schema of its arguments.
  final mcp.JsonObject inputSchema;

  /// Hints about what the tool changes.
  final ToolAnnotations annotations;
}

/// What a tool changes, as the hints of MCP.
final class ToolAnnotations {
  /// The hints of a tool.
  const ToolAnnotations({
    this.readOnlyHint = false,
    this.destructiveHint = false,
    this.idempotentHint = false,
  });

  /// A tool that changes nothing.
  static const readOnly =
      ToolAnnotations(readOnlyHint: true, idempotentHint: true);

  /// It changes nothing.
  final bool readOnlyHint;

  /// It may delete or overwrite.
  final bool destructiveHint;

  /// Calling it again with the same arguments changes nothing more.
  final bool idempotentHint;

  /// The annotations of the MCP library.
  mcp.ToolAnnotations get toMcp => mcp.ToolAnnotations(
        readOnlyHint: readOnlyHint,
        destructiveHint: destructiveHint,
        idempotentHint: idempotentHint,
        openWorldHint: false,
      );
}

/// The JSON Schemas of the arguments of the tools.
abstract final class Schema {
  /// A text.
  static mcp.JsonSchema string({String? description, List<String>? values}) =>
      values == null
          ? mcp.JsonSchema.string(description: description)
          : mcp.JsonSchema.fromJson({
              'type': 'string',
              'enum': values,
              if (description != null) 'description': description,
            });

  /// `true` or `false`.
  static mcp.JsonSchema boolean({String? description}) =>
      mcp.JsonSchema.boolean(description: description);

  /// A list of texts.
  static mcp.JsonSchema strings({String? description}) => mcp.JsonSchema.array(
        description: description,
        items: mcp.JsonSchema.string(),
      );

  /// `true`, `false` or `null`.
  static mcp.JsonSchema nullableBoolean({String? description}) =>
      mcp.JsonSchema.fromJson({
        'type': ['boolean', 'null'],
        if (description != null) 'description': description,
      });

  /// An object with [properties], [required] ones among them.
  static mcp.JsonObject object({
    Map<String, mcp.JsonSchema>? properties,
    List<String>? required,
  }) =>
      mcp.JsonSchema.object(
        properties: properties ?? const {},
        required: required,
      );
}
