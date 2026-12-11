import { strict as assert } from 'node:assert';
import { test } from 'node:test';

import {
  ProjectStatus,
  createdPaths,
  describeVariant,
  newestVariant,
  nextId,
  parseStatus,
  resolveTarget,
  snakeCase,
  splitCommand,
  classAtOffset,
} from '../src/model';

const status: ProjectStatus = parseStatus(`Resolving dependencies...
{
  "environments": ["dev", "prd"],
  "protectedEnvironments": ["prd"],
  "features": [
    {
      "id": "checkout",
      "description": "Checkout flow",
      "type": "CheckoutEntry",
      "path": "lib/features/checkout/checkout.dart",
      "environments": {"dev": "auto", "prd": "v1"},
      "variants": [
        {"id": "v1", "className": "CheckoutV1", "path": "lib/features/checkout/v1/checkout_v1.dart",
         "status": "live", "flag": null, "isDefault": true, "minAppVersion": null, "maxAppVersion": null},
        {"id": "v10", "className": "CheckoutV10", "path": "lib/features/checkout/v10/checkout_v10.dart",
         "status": "dev", "flag": "checkout_v10", "isDefault": false, "minAppVersion": "4.2.0", "maxAppVersion": null},
        {"id": "v2", "className": "CheckoutV2", "path": "lib/features/checkout/checkout_v2.dart",
         "status": "rollout", "flag": "checkout_v2", "isDefault": false, "minAppVersion": null, "maxAppVersion": null}
      ]
    }
  ],
  "issues": []
}`);

test('parseStatus skips noise before the JSON', () => {
  assert.equal(status.features[0].id, 'checkout');
});

test('resolveTarget finds the variant of a folder or file inside it', () => {
  assert.deepEqual(resolveTarget(status, 'lib/features/checkout/v1'), {
    feature: 'checkout',
    from: 'v1',
  });
  assert.deepEqual(resolveTarget(status, 'lib/features/checkout/v1/widgets/a.dart'), {
    feature: 'checkout',
    from: 'v1',
  });
  // Variant not in its own folder: only its file matches.
  assert.deepEqual(resolveTarget(status, 'lib/features/checkout/checkout_v2.dart'), {
    feature: 'checkout',
    from: 'v2',
  });
});

test('resolveTarget falls back to the feature folder', () => {
  assert.deepEqual(resolveTarget(status, 'lib/features/checkout'), { feature: 'checkout' });
  assert.deepEqual(resolveTarget(status, 'lib/features/checkout/checkout.dart'), {
    feature: 'checkout',
  });
  assert.equal(resolveTarget(status, 'lib/main.dart'), undefined);
  // A sibling folder with a common prefix is not inside the feature.
  assert.equal(resolveTarget(status, 'lib/features/checkout_extra/x.dart'), undefined);
});

test('nextId and newestVariant use natural order', () => {
  assert.equal(nextId(['v1', 'v2', 'v10']), 'v11');
  assert.equal(nextId([]), 'v1');
  assert.equal(newestVariant(status.features[0])?.id, 'v10');
});

test('describeVariant', () => {
  assert.equal(describeVariant(status.features[0].variants[0]), 'live · default');
  assert.equal(
    describeVariant(status.features[0].variants[1]),
    'dev · flag checkout_v10 · app ≥4.2.0',
  );
});

test('createdPaths reads CLI output, with or without colors', () => {
  const out = '\x1b[32mcreated\x1b[0m lib/a/v3/a_v3.dart\ncreated lib/a/v3/b.dart\nupdated x';
  assert.deepEqual(createdPaths(out), ['lib/a/v3/a_v3.dart', 'lib/a/v3/b.dart']);
});

test('splitCommand keeps quoted parts', () => {
  assert.deepEqual(splitCommand('dart run varia_cli:varia'), ['dart', 'run', 'varia_cli:varia']);
  assert.deepEqual(splitCommand('"/opt/my dart/dart" run x'), ['/opt/my dart/dart', 'run', 'x']);
});

import {
  describeRuntimeFeature,
  describeRuntimeFlag,
  flagChoices,
  parseRuntimeState,
  variantChoices,
} from '../src/model';

const runtimeBody = {
  type: '_extensionType',
  method: 'ext.varia.getState',
  attached: true,
  environment: 'dev',
  appVersion: '4.2.0',
  features: [
    {
      id: 'checkout', description: 'Checkout flow', active: 'v2', reason: 'flag',
      trace: ['v2: flag "checkout_v2" on (environment)'], override: null,
      variants: [
        { id: 'v1', status: 'live', flag: null, isDefault: true },
        { id: 'v2', status: 'rollout', flag: 'checkout_v2', isDefault: false },
      ],
    },
  ],
  flags: [{ name: 'checkout_v2', value: true, source: 'environment', override: null }],
  issues: [],
};

test('parseRuntimeState reads a callService body and rejects others', () => {
  const state = parseRuntimeState(runtimeBody);
  assert.equal(state?.environment, 'dev');
  assert.equal(state?.features[0].active, 'v2');
  assert.equal(parseRuntimeState({ attached: false }), undefined);
  assert.equal(parseRuntimeState(undefined), undefined);
});

test('runtime descriptions and choices', () => {
  const state = parseRuntimeState(runtimeBody)!;
  const feature = state.features[0];
  assert.equal(describeRuntimeFeature(feature), 'v2 · flag');
  assert.equal(describeRuntimeFeature({ ...feature, override: 'v1', active: 'v1' }), 'v1 · override');
  assert.equal(describeRuntimeFlag(state.flags[0]), 'on · environment');
  assert.deepEqual(variantChoices(feature).map((c) => [c.label, c.value, c.picked]), [
    ['auto', '', true],
    ['v1', 'v1', false],
    ['v2', 'v2', false],
    ['off', 'off', false],
  ]);
  assert.deepEqual(flagChoices({ ...state.flags[0], override: false }).map((c) => c.picked), [
    false,
    false,
    true,
  ]);
});

import { describeEnvironments, pinnedIn, variantFolder } from '../src/model';

test('environment summary and pins', () => {
  const feature = status.features[0];
  assert.equal(describeEnvironments(feature), 'dev=auto  prd=v1');
  assert.deepEqual(pinnedIn(feature, 'v1'), ['prd']);
  assert.deepEqual(pinnedIn(feature, 'v2'), []);
});

test('variantFolder only for folders named after the variant', () => {
  const [v1, , v2] = status.features[0].variants;
  assert.equal(variantFolder(v1), 'lib/features/checkout/v1');
  assert.equal(variantFolder(v2), undefined);
});

test('resolveTarget accepts Windows paths and trailing slashes', () => {
  assert.deepEqual(resolveTarget(status, 'lib\\features\\checkout\\v1\\'), {
    feature: 'checkout',
    from: 'v1',
  });
});

test('createdPaths ignores other lines', () => {
  assert.deepEqual(createdPaths('would create lib/a.dart\nupdated lib/b.dart\n'), []);
});

test('runtime flags and off features', () => {
  const state = parseRuntimeState({ ...runtimeBody, features: [
    { ...runtimeBody.features[0], active: null, reason: 'environment' },
  ] })!;
  assert.equal(describeRuntimeFeature(state.features[0]), 'off · environment');
  assert.equal(variantChoices(state.features[0]).find((c) => c.label === 'off')?.value, 'off');
});

test('classAtOffset finds the class under the cursor', () => {
  const source = [
    "import 'x.dart';",
    '',
    '/// Doc.',
    '@immutable',
    'class First {',
    '  void a() {}',
    '}',
    '',
    'abstract base class Second extends First {',
    '  void b() {}',
    '}',
  ].join('\n');
  assert.equal(classAtOffset(source, 0), undefined);
  assert.equal(classAtOffset(source, source.indexOf('void a')), 'First');
  assert.equal(classAtOffset(source, source.indexOf('void b')), 'Second');
  assert.equal(classAtOffset(source, source.indexOf('class First') + 8), 'First');
});

test('snakeCase turns a class name into a feature id', () => {
  assert.equal(snakeCase('CheckoutPage'), 'checkout_page');
  assert.equal(snakeCase('PIXPayment'), 'pix_payment');
  assert.equal(snakeCase('Payment2Service'), 'payment2_service');
});

test('describeVariant shows owner, ticket, expiry and release', () => {
  assert.equal(
    describeVariant({
      id: 'v3', className: 'C', path: 'x', status: 'dev', flag: 'f', isDefault: false,
      minAppVersion: null, maxAppVersion: null, owner: 'payments', ticket: 'PAY-1',
      expires: '2020-01-01', expired: true, inRelease: false,
    }),
    'dev · flag f · payments · PAY-1 · expired 2020-01-01 · not in release',
  );
});
