// Material moved to package:material_ui in Flutter 3.47; kept here so the
// package still supports older Flutter versions.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:varia/varia.dart';

import 'material_scope.dart';
import 'scope.dart';

/// In-app panel for QA and developers: see which variant of every feature is
/// active and why, and override variants and flags at runtime.
///
/// Push it as a page, or use [VariaDebugOverlay] to get a floating handle.
class VariaDebugPanel extends StatelessWidget {
  const VariaDebugPanel({super.key, this.onClose});

  /// Called by the close button. When `null` the panel pops its route.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) =>
      VariaMaterialScope(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final varia = VariaScope.of(context);
    final overrides = varia.overrides;
    final overrideCount = overrides.variants.length + overrides.flags.length;
    final issues = varia.validate();
    final features = varia.features.toList()
      ..sort((a, b) => a.id.compareTo(b.id));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Varia'),
        leading: IconButton(
          key: const Key('varia-close'),
          icon: const Icon(Icons.close),
          onPressed: onClose ?? () => Navigator.of(context).maybePop(),
        ),
        actions: [
          TextButton(
            onPressed: overrideCount == 0 ? null : overrides.clear,
            child: Text('Reset ($overrideCount)'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _Header(varia: varia),
          for (final issue in issues)
            ListTile(
              dense: true,
              leading: const Icon(Icons.warning_amber, color: Colors.orange),
              title: Text(issue),
            ),
          const _SectionTitle('Features'),
          for (final feature in features)
            _FeatureTile(varia: varia, feature: feature),
          if (varia.allFlags.isNotEmpty) ...[
            const _SectionTitle('Flags'),
            for (final flag in varia.allFlags)
              _FlagTile(varia: varia, flag: flag),
          ],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.varia});

  final Varia varia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          Chip(
            avatar: const Icon(Icons.public, size: 18),
            label: Text('env: ${varia.environment.name}'),
          ),
          Chip(
            avatar: const Icon(Icons.phone_iphone, size: 18),
            label: Text('app: ${varia.appVersion ?? 'unknown'}'),
          ),
          Chip(
            avatar: const Icon(Icons.layers_outlined, size: 18),
            label: Text('${varia.features.length} features'),
            backgroundColor: theme.colorScheme.secondaryContainer,
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.varia, required this.feature});

  final Varia varia;
  final FeatureDefinition feature;

  @override
  Widget build(BuildContext context) {
    final resolution = varia.resolve(feature.id);
    final override = varia.overrides.variantFor(feature.id);
    final active = resolution.variantId ?? FeatureDefinition.offId;
    final theme = Theme.of(context);

    return ExpansionTile(
      key: PageStorageKey('varia-feature-${feature.id}'),
      title: Text(feature.id),
      subtitle: Text(
        '$active · ${resolution.reason.name}'
        '${feature.description == null ? '' : ' · ${feature.description}'}',
      ),
      leading: Icon(
        resolution.isOff ? Icons.toggle_off_outlined : Icons.toggle_on,
        color:
            resolution.isOff ? theme.disabledColor : theme.colorScheme.primary,
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _choice(context, 'auto', null, override == null),
            for (final variant in feature.variants)
              _choice(
                context,
                '${variant.id}${variant.isDefault ? ' ★' : ''}'
                ' · ${variant.status.name}',
                variant.id,
                override == variant.id,
              ),
            _choice(context, 'off', FeatureDefinition.offId,
                override == FeatureDefinition.offId),
          ],
        ),
        const SizedBox(height: 8),
        for (final step in resolution.trace)
          Text('• $step', style: theme.textTheme.bodySmall),
        // Who to ask about the active variant.
        if (feature.variant(active) case final variant?)
          if ((variant.owner ?? feature.owner) != null ||
              variant.ticket != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                [
                  if ((variant.owner ?? feature.owner) case final owner?)
                    'owner $owner',
                  if (variant.ticket case final ticket?) ticket,
                ].join(' · '),
                style: theme.textTheme.bodySmall,
              ),
            ),
      ],
    );
  }

  Widget _choice(
          BuildContext context, String label, String? value, bool selected) =>
      ChoiceChip(
        key: Key('varia-${feature.id}-${value ?? 'auto'}'),
        label: Text(label),
        selected: selected,
        onSelected: (_) => varia.overrides.setVariant(feature.id, value),
      );
}

class _FlagTile extends StatelessWidget {
  const _FlagTile({required this.varia, required this.flag});

  final Varia varia;
  final String flag;

  @override
  Widget build(BuildContext context) {
    final (value, source) = varia.flagState(flag);
    final override = varia.overrides.flag(flag);
    return ListTile(
      title: Text(flag),
      subtitle: Text('${value ? 'on' : 'off'} · ${source.name}'),
      trailing: Wrap(
        spacing: 4,
        children: [
          for (final (label, option) in const [
            ('auto', null),
            ('on', true),
            ('off', false),
          ])
            ChoiceChip(
              key: Key('varia-flag-$flag-$label'),
              label: Text(label),
              selected: override == option,
              onSelected: (_) => varia.overrides.setFlag(flag, option),
            ),
        ],
      ),
    );
  }
}
