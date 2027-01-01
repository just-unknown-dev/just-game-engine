/// The kinds of nodes behaviour trees are made of, by name.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show BehaviorNodeData;

import '../ecs/serialization/field_type.dart';
import 'behavior_node.dart';
import 'behavior_nodes.dart';
import 'utility.dart';

/// What a kind is in a tree.
enum BtKind {
  /// Runs other nodes.
  composite,

  /// Does something.
  task,

  /// Sits on a node: whether it runs, what becomes of its result.
  decorator,

  /// Goes on beside a node.
  service,
}

/// A setting of a kind, as the editor shows it.
final class BtParam {
  /// A setting called [name].
  const BtParam(
    this.name,
    this.kind, {
    this.defaultValue,
    this.label = '',
    this.description = '',
    this.options = const [],
    this.min,
    this.max,
    this.isValueName = false,
    this.fileExtensions,
  });

  /// Its name in the file.
  final String name;

  /// What it holds.
  final FieldType kind;

  /// What it is when the file does not say.
  final Object? defaultValue;

  /// What it is called, for a person; empty for [name].
  final String label;

  /// What it does, for a person.
  final String description;

  /// What it may be, for one of a few.
  final List<String> options;

  /// The least and the most a number may be.
  final double? min, max;

  /// Whether it names a value on the blackboard.
  final bool isValueName;

  /// The files it may name.
  final List<String>? fileExtensions;
}

/// The settings of a node, each at its default where the file says nothing.
final class BtParams {
  /// [given], over the defaults of [of].
  BtParams(this.given, [List<BtParam> of = const []])
    : _defaults = {for (final p in of) p.name: p.defaultValue};

  /// What the file says.
  final Map<String, dynamic> given;

  final Map<String, Object?> _defaults;

  /// The setting called [name].
  Object? operator [](String name) => given[name] ?? _defaults[name];

  /// The number called [name]; 0 when it is none.
  double number(String name) => switch (this[name]) {
    final num v => v.toDouble(),
    _ => 0,
  };

  /// The whole number called [name]; 0 when it is none.
  int whole(String name) => number(name).round();

  /// The text called [name]; empty when it is none.
  String text(String name) => switch (this[name]) {
    final String v => v,
    _ => '',
  };

  /// Whether [name] is `true`.
  bool isOn(String name) => this[name] == true;

  /// The one of [values] called [name]; the first when none is.
  T one<T extends Enum>(String name, List<T> values) => values.firstWhere(
    (v) => v.name == this[name],
    orElse: () => values.first,
  );
}

/// A kind of node, decorator or service.
final class BtNodeType {
  /// A kind called [type] in files.
  const BtNodeType(
    this.type, {
    required this.kind,
    required this.label,
    this.description = '',
    this.params = const [],
    this.group = 'Game',
    this.node,
    this.decorator,
    this.service,
  });

  /// Its name in files.
  final String type;

  /// What it is in a tree.
  final BtKind kind;

  /// Its name, for a person.
  final String label;

  /// What it does, for a person.
  final String description;

  /// Its settings.
  final List<BtParam> params;

  /// Where the editor lists it.
  final String group;

  /// Makes a node of it; for a composite or a task.
  final BtNode Function(BtParams params)? node;

  /// Makes a decorator of it.
  final BtDecorator Function(BtParams params)? decorator;

  /// Makes a service of it.
  final BtService Function(BtParams params)? service;
}

/// The kinds of nodes an engine knows: the engine's own, and what kits and
/// the game add.
///
/// ```dart
/// world.context.ai.nodes
///   ..task('shoot', (run, params) {
///     shootAt(run.entity, run.blackboard.get<Entity>('target'));
///     return BtStatus.success;
///   }, label: 'Shoot')
///   ..condition('isHurt', (run, params) => healthOf(run.entity) < 30);
/// ```
final class BtNodeTypes {
  /// With the engine's own.
  BtNodeTypes() {
    _builtIn.forEach(add);
  }

  final Map<String, BtNodeType> _types = {};
  final Set<String> _reported = {};

  /// Every kind, in the order it was added.
  Iterable<BtNodeType> get all => _types.values;

  /// The kind called [type], or null.
  BtNodeType? find(String type) => _types[type];

  /// Adds [type], in place of one of the same name.
  void add(BtNodeType type) => _types[type.type] = type;

  /// Adds a task that runs [action] at each tick until it is done.
  void task(
    String type,
    BtStatus Function(BtRun run, BtParams params) action, {
    String? label,
    String description = '',
    List<BtParam> params = const [],
    String group = 'Game',
  }) => add(
    BtNodeType(
      type,
      kind: BtKind.task,
      label: label ?? type,
      description: description,
      params: params,
      group: group,
      node: (p) => BtAction((run) => action(run, p)),
    ),
  );

  /// Adds a decorator that lets its node run while [check] holds.
  void condition(
    String type,
    bool Function(BtRun run, BtParams params) check, {
    String? label,
    String description = '',
    List<BtParam> params = const [],
    String group = 'Game',
  }) => add(
    BtNodeType(
      type,
      kind: BtKind.decorator,
      label: label ?? type,
      description: description,
      params: [...params, ..._checking],
      group: group,
      decorator: (p) => BtCheck(
        (run) => check(run, p),
        keepsChecking: p.isOn('keepsChecking'),
        takesOver: p.isOn('takesOver'),
      ),
    ),
  );

  /// Adds a service that runs [action] every so often.
  void service(
    String type,
    void Function(BtRun run, BtParams params) action, {
    String? label,
    String description = '',
    List<BtParam> params = const [],
    String group = 'Game',
  }) => add(
    BtNodeType(
      type,
      kind: BtKind.service,
      label: label ?? type,
      description: description,
      params: [...params, _interval],
      group: group,
      service: (p) =>
          BtDo((run) => action(run, p))..interval = p.number('interval'),
    ),
  );

  /// A new node as [data] has it, without its children. One of a kind that
  /// is not registered always fails.
  BtNode makeNode(BehaviorNodeData data) {
    final type = _types[data.type];
    final make = type?.node;
    final BtNode node;
    if (make == null) {
      _missing(data.type);
      node = BtAction((_) => BtStatus.failure);
    } else {
      node = make(BtParams(data.params, type!.params));
    }
    return node
      ..id = data.id
      ..decorators = [
        for (final d in data.decorators)
          if (_types[d.type] case BtNodeType(:final params, :final decorator?))
            decorator(BtParams(d.params, params))
          else
            _never(d.type),
      ]
      ..services = [
        for (final s in data.services)
          if (_types[s.type] case BtNodeType(:final params, :final service?))
            service(BtParams(s.params, params)),
      ];
  }

  BtDecorator _never(String type) {
    _missing(type);
    return BtCheck((_) => false);
  }

  void _missing(String type) {
    if (!_reported.add(type)) return;
    debugPrint(
      'Behaviour trees: nothing is registered as "$type". Add it to '
      '`context.ai.nodes` before the level loads.',
    );
  }
}

const _interval = BtParam(
  'interval',
  FieldTypes.decimal,
  defaultValue: 0.5,
  label: 'Every',
  description: 'Seconds between two updates.',
  min: 0,
);

const _checking = [
  BtParam(
    'keepsChecking',
    FieldTypes.boolean,
    defaultValue: true,
    label: 'Keep checking',
    description: 'Cut the node short when it no longer holds.',
  ),
  BtParam(
    'takesOver',
    FieldTypes.boolean,
    defaultValue: false,
    label: 'Takes over',
    description:
        'In a Selector, cut a later node short as soon as this one may run.',
  ),
];

BtParam _valueName(
  String name,
  String label, {
  String or = '',
  String about = '',
}) => BtParam(
  name,
  FieldTypes.text,
  defaultValue: or,
  label: label,
  description: about,
  isValueName: true,
);

BtParam _seconds(String name, String label, double or, [String about = '']) =>
    BtParam(
      name,
      FieldTypes.decimal,
      defaultValue: or,
      label: label,
      description: about,
      min: 0,
    );

List<BtNodeType> get _builtIn => [
  BtNodeType(
    'selector',
    kind: BtKind.composite,
    label: 'Selector',
    group: 'Order',
    description: 'Runs the first child that works.',
    node: (_) => BtSelector(),
  ),
  BtNodeType(
    'sequence',
    kind: BtKind.composite,
    label: 'Sequence',
    group: 'Order',
    description: 'Runs its children one after another while they succeed.',
    node: (_) => BtSequence(),
  ),
  BtNodeType(
    'parallel',
    kind: BtKind.composite,
    label: 'Parallel',
    group: 'Order',
    description: 'Runs all its children at once.',
    params: const [
      BtParam(
        'untilFirst',
        FieldTypes.boolean,
        defaultValue: false,
        label: 'Until the first ends',
        description: 'Ends with the first child, rather than wait for all.',
      ),
    ],
    node: (p) => BtParallel(untilFirst: p.isOn('untilFirst')),
  ),
  BtNodeType(
    'random',
    kind: BtKind.composite,
    label: 'Random',
    group: 'Order',
    description: 'Runs one of its children by chance.',
    params: const [
      BtParam(
        'weights',
        FieldTypes.list,
        defaultValue: <double>[],
        label: 'Weights',
        description: 'How likely each child is, by its place; 1 beyond them.',
      ),
    ],
    node: (p) => BtRandom(
      weights: [
        for (final w in p['weights'] as List? ?? const [])
          if (w is num) w.toDouble(),
      ],
    ),
  ),
  BtNodeType(
    'utility',
    kind: BtKind.composite,
    label: 'Most worth',
    group: 'Order',
    description:
        'Runs the child worth most now, by the Score decorators on them.',
    params: [
      _seconds('recheck', 'Look again every', 0.5),
      const BtParam(
        'margin',
        FieldTypes.decimal,
        defaultValue: 0.1,
        label: 'Margin',
        description: 'How much more another must be worth to take over.',
        min: 0,
      ),
    ],
    node: (p) =>
        BtUtility(recheck: p.number('recheck'), margin: p.number('margin')),
  ),
  BtNodeType(
    'subtree',
    kind: BtKind.task,
    label: 'Another tree',
    group: 'Order',
    description: 'Runs another behaviour tree in its place.',
    params: const [
      BtParam(
        'path',
        FieldTypes.assetRef,
        defaultValue: '',
        label: 'Tree',
        fileExtensions: ['bt.json'],
      ),
    ],
    node: (p) => BtSubtree(p.text('path')),
  ),

  // Tasks.
  BtNodeType(
    'moveTo',
    kind: BtKind.task,
    label: 'Go to',
    group: 'Move',
    description: 'Goes to a place or an entity on the blackboard.',
    params: [
      _valueName('to', 'To', or: 'targetAt'),
      const BtParam(
        'speed',
        FieldTypes.decimal,
        defaultValue: 0,
        label: 'Speed',
        description: 'Units a second; 0 for its own.',
        min: 0,
      ),
      const BtParam(
        'within',
        FieldTypes.decimal,
        defaultValue: 0.5,
        label: 'Within',
        description: 'How near is there.',
        min: 0,
      ),
    ],
    node: (p) => BtMoveTo(
      p.text('to'),
      speed: p.number('speed') > 0 ? p.number('speed') : null,
      within: p.number('within'),
    ),
  ),
  BtNodeType(
    'findPlace',
    kind: BtKind.task,
    label: 'Find a place',
    group: 'Move',
    description: 'Picks somewhere to go and puts it on the blackboard.',
    params: [
      _valueName('into', 'Put it in', or: 'place'),
      _valueName('around', 'Around', about: 'Empty for where it stands.'),
      const BtParam(
        'radius',
        FieldTypes.decimal,
        defaultValue: 10,
        label: 'Radius',
        min: 0,
      ),
    ],
    node: (p) => BtFindPlace(
      p.text('into'),
      around: p.text('around'),
      radius: p.number('radius'),
    ),
  ),
  BtNodeType(
    'face',
    kind: BtKind.task,
    label: 'Face',
    group: 'Move',
    description: 'Turns to face a place or an entity.',
    params: [
      _valueName('to', 'Towards', or: 'targetAt'),
      const BtParam(
        'speed',
        FieldTypes.decimal,
        defaultValue: 6,
        label: 'Turn speed',
        description: 'Radians a second.',
        min: 0,
      ),
      const BtParam(
        'keep',
        FieldTypes.boolean,
        defaultValue: false,
        label: 'Keep facing it',
        description: 'Goes on until it is cut short.',
      ),
    ],
    node: (p) =>
        BtFace(p.text('to'), speed: p.number('speed'), keep: p.isOn('keep')),
  ),
  BtNodeType(
    'wait',
    kind: BtKind.task,
    label: 'Wait',
    group: 'Do',
    params: [
      _seconds('seconds', 'Seconds', 1),
      _seconds('spread', 'And up to', 0, 'So much longer, by chance.'),
    ],
    node: (p) => BtWait(p.number('seconds'), spread: p.number('spread')),
  ),
  BtNodeType(
    'set',
    kind: BtKind.task,
    label: 'Set a value',
    group: 'Do',
    description: 'Sets a value on the blackboard.',
    params: [
      _valueName('key', 'Value'),
      const BtParam(
        'value',
        FieldTypes.unknown,
        label: 'To',
        description: r'Empty removes it; $name copies another value.',
      ),
    ],
    node: (p) => BtSet(p.text('key'), p['value']),
  ),
  BtNodeType(
    'animate',
    kind: BtKind.task,
    label: 'Animate',
    group: 'Do',
    description: "Sets a parameter of the entity's animator.",
    params: const [
      BtParam(
        'parameter',
        FieldTypes.text,
        defaultValue: '',
        label: 'Parameter',
      ),
      BtParam(
        'value',
        FieldTypes.unknown,
        defaultValue: true,
        label: 'To',
        description: 'true for a trigger.',
      ),
    ],
    node: (p) => BtAnimate(p.text('parameter'), p['value'] ?? true),
  ),
  BtNodeType(
    'signal',
    kind: BtKind.task,
    label: 'Signal',
    group: 'Do',
    description: 'Tells the game (AiSignalEvent).',
    params: const [
      BtParam('name', FieldTypes.text, defaultValue: '', label: 'Name'),
    ],
    node: (p) => BtSignal(p.text('name')),
  ),
  BtNodeType(
    'log',
    kind: BtKind.task,
    label: 'Write a line',
    group: 'Do',
    description: 'Writes to the console; {name} shows a value.',
    params: const [
      BtParam('text', FieldTypes.text, defaultValue: '', label: 'Text'),
    ],
    node: (p) => BtLog(p.text('text')),
  ),

  // Decorators.
  BtNodeType(
    'compare',
    kind: BtKind.decorator,
    label: 'If a value',
    group: 'Conditions',
    description: 'Runs the node while a value on the blackboard is as asked.',
    params: [
      _valueName('key', 'Value', or: 'target'),
      BtParam(
        'test',
        FieldTypes.enumeration,
        defaultValue: BtTest.isSet.name,
        label: 'Is',
        options: [for (final t in BtTest.values) t.name],
      ),
      const BtParam(
        'value',
        FieldTypes.unknown,
        label: 'Than / to',
        description: r'$name compares with another value.',
      ),
      ..._checking,
    ],
    decorator: (p) => BtCompare(
      p.text('key'),
      test: p.one('test', BtTest.values),
      value: p['value'],
      keepsChecking: p.isOn('keepsChecking'),
      takesOver: p.isOn('takesOver'),
    ),
  ),
  BtNodeType(
    'chance',
    kind: BtKind.decorator,
    label: 'By chance',
    group: 'Conditions',
    params: const [
      BtParam(
        'chance',
        FieldTypes.decimal,
        defaultValue: 0.5,
        label: 'Chance',
        description: '0 never, 1 always.',
        min: 0,
        max: 1,
      ),
    ],
    decorator: (p) => BtChance(p.number('chance')),
  ),
  BtNodeType(
    'cooldown',
    kind: BtKind.decorator,
    label: 'Cooldown',
    group: 'Conditions',
    description: 'Keeps the node from beginning again for a while.',
    params: [
      _seconds('seconds', 'Seconds', 5),
      _seconds('spread', 'And up to', 0),
    ],
    decorator: (p) =>
        BtCooldown(p.number('seconds'), spread: p.number('spread')),
  ),
  BtNodeType(
    'token',
    kind: BtKind.decorator,
    label: 'Take turns',
    group: 'Conditions',
    description: 'Only so many of the squad run the node at once.',
    params: [
      const BtParam(
        'name',
        FieldTypes.text,
        defaultValue: 'attack',
        label: 'Token',
      ),
      const BtParam(
        'most',
        FieldTypes.integer,
        defaultValue: 1,
        label: 'At once',
        min: 1,
      ),
      _seconds('rest', 'Rest', 0, 'Before the same one may again.'),
    ],
    decorator: (p) =>
        BtToken(p.text('name'), most: p.whole('most'), rest: p.number('rest')),
  ),
  BtNodeType(
    'timeLimit',
    kind: BtKind.decorator,
    label: 'Time limit',
    group: 'Results',
    description: 'Fails the node when it takes too long.',
    params: [_seconds('seconds', 'Seconds', 5)],
    decorator: (p) => BtTimeLimit(p.number('seconds')),
  ),
  BtNodeType(
    'repeat',
    kind: BtKind.decorator,
    label: 'Repeat',
    group: 'Results',
    params: const [
      BtParam(
        'times',
        FieldTypes.integer,
        defaultValue: 0,
        label: 'Times',
        description: '0 for ever.',
        min: 0,
      ),
      BtParam(
        'untilFailure',
        FieldTypes.boolean,
        defaultValue: false,
        label: 'Until it fails',
      ),
    ],
    decorator: (p) =>
        BtRepeat(times: p.whole('times'), untilFailure: p.isOn('untilFailure')),
  ),
  BtNodeType(
    'invert',
    kind: BtKind.decorator,
    label: 'Not',
    group: 'Results',
    description: 'Turns success into failure and back.',
    decorator: (_) => BtInvert(),
  ),
  BtNodeType(
    'alwaysSucceed',
    kind: BtKind.decorator,
    label: 'Always succeed',
    group: 'Results',
    decorator: (_) => BtAlwaysSucceed(),
  ),
  BtNodeType(
    'score',
    kind: BtKind.decorator,
    label: 'Score',
    group: 'Results',
    description: 'What the node is worth to a Most worth above it.',
    params: const [
      BtParam(
        'considerations',
        FieldTypes.list,
        defaultValue: <Object>[],
        label: 'Depends on',
      ),
      BtParam(
        'weight',
        FieldTypes.decimal,
        defaultValue: 1,
        label: 'Weight',
        min: 0,
      ),
    ],
    decorator: (p) => BtScore([
      for (final c in p['considerations'] as List? ?? const [])
        if (c is Map) Consideration.fromJson(c.cast()),
    ], weight: p.number('weight')),
  ),

  // Services.
  BtNodeType(
    'measure',
    kind: BtKind.service,
    label: 'Measure distance',
    group: 'Beside it',
    description: 'Keeps how far it is to something on the blackboard.',
    params: [
      _valueName('to', 'To', or: 'targetAt'),
      _valueName('into', 'Put it in', or: 'distance'),
      _interval,
    ],
    service: (p) =>
        BtMeasure(p.text('to'), p.text('into'))
          ..interval = p.number('interval'),
  ),
];
