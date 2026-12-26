/// What an entity was, as JSON, and put back: what a saved game and a
/// streamed cell that went keep of it.
library;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:meta/meta.dart' show internal;

import '../transform/children_component.dart';
import '../transform/parent_component.dart';
import '../transform/transform_component.dart';
import '../world.dart';
import 'component_codec.dart';
import 'component_definition.dart';
import 'field_type.dart';

/// Reads and writes an entity's components, whether it is on, and what they
/// keep beyond their definitions ([SavesState]).
@internal
abstract final class EntityState {
  /// [entity] as it is: its components (the links to its parent and
  /// children left out), and the world's origin, so its place is a true one.
  /// It stays as it is while the entity changes.
  static Map<String, dynamic> of(World world, Entity entity) =>
      EntityShot.of(world, entity).toJson();

  /// [v], JSON values, as a copy: a definition may hand out a list its
  /// component goes on using.
  static Object? detached(Object? v) {
    if (v is Map) {
      final out = <String, dynamic>{};
      v.forEach((key, value) {
        out[key as String] = value is Map || value is List
            ? detached(value)
            : value;
      });
      return out;
    }
    if (v is List) {
      final out = List<dynamic>.of(v);
      for (var i = 0; i < out.length; i++) {
        final x = out[i];
        if (x is Map || x is List) out[i] = detached(x);
      }
      return out;
    }
    return v;
  }

  /// Puts [saved] ([of]'s) back on [entity]: values that differ are written
  /// into the components it has, what it lacks is added, and what it has
  /// gained since is taken off. Returns whether anything changed.
  static bool restore(World world, Entity entity, Map<String, dynamic> saved) {
    final codecs = world.context.definitions;
    final then = saved['origin'];
    final now = world.floatingOrigin.offset;
    final moved = Vector3(
      (then is List ? (then[0] as num).toDouble() : 0) - now.x,
      (then is List ? (then[1] as num).toDouble() : 0) - now.y,
      (then is List ? (then[2] as num).toDouble() : 0) - now.z,
    );
    final shifted = moved.x != 0 || moved.y != 0 || moved.z != 0;
    final kept = <Type>{};
    var changed = false, placed = false;

    Component? add(Map<String, dynamic> json) {
      final made = codecs.decode(json);
      if (made == null) return null;
      if (made is TransformComponent && shifted) {
        made.position.add(moved);
        made.prevPosition.setFrom(made.position);
      }
      entity.addComponent(made);
      changed = true;
      if (made is TransformComponent) placed = true;
      return made;
    }

    for (final raw in (saved['components'] as List? ?? const [])) {
      final json = (raw as Map).cast<String, dynamic>();
      final definition = codecs.definitionByType('${json['type']}');
      Component? has;
      if (definition != null) {
        for (final c in entity.components) {
          if (identical(codecs.definitionFor(c), definition)) {
            has = c;
            break;
          }
        }
      }
      if (has == null) {
        final made = add(json);
        if (made != null) kept.add(made.componentType);
        continue;
      }
      kept.add(has.componentType);
      if (has is TransformComponent) {
        final to = codecs.decode(json)! as TransformComponent;
        if (shifted) to.position.add(moved);
        if (_place(has, to)) changed = placed = true;
        continue;
      }
      if (_write(definition!, has, json)) changed = true;
    }
    for (final c in [...entity.components]) {
      if (c is ParentComponent || c is ChildrenComponent) continue;
      if (kept.contains(c.componentType) || !codecs.canEncode(c)) continue;
      entity.removeComponentByType(c.componentType);
      changed = true;
    }
    if (saved['state'] case final Map states) {
      for (final c in entity.components) {
        if (c is! SavesState) continue;
        final state = states[codecs.forComponent(c)?.type];
        if (state is Map) {
          (c as SavesState).restoreState(state.cast<String, dynamic>());
          changed = true;
        }
      }
    }
    if (saved['enabled'] case final bool on when on != entity.isActive) {
      entity.isActive = on;
      changed = true;
    }
    if (placed) {
      // Its own place counts, not its old one under its parent.
      entity.getComponent<ParentComponent>()?.invalidateLocal();
      world.transformHierarchy.propagateFrom(entity);
    }
    return changed;
  }

  static bool _place(TransformComponent from, TransformComponent to) {
    if (from.position == to.position &&
        from.scale == to.scale &&
        from.eulerX == to.eulerX &&
        from.eulerY == to.eulerY &&
        from.angle == to.angle) {
      return false;
    }
    from.position.setFrom(to.position);
    from.scale.setFrom(to.scale);
    from
      ..setEuler(to.eulerX, to.eulerY, to.angle)
      ..capturePrevious();
    return true;
  }

  /// Writes the fields of [json] that differ into [component].
  static bool _write(
    ComponentDefinition<Component> definition,
    Component component,
    Map<String, dynamic> json,
  ) {
    final fields = json['fields'];
    if (fields is! Map) return false;
    var changed = false;
    for (final f in definition.fields) {
      if (!fields.containsKey(f.name)) continue;
      final to = fields[f.name];
      if (_same(f.encodeFrom(component), to)) continue;
      f.decodeInto(component, to);
      changed = true;
    }
    if (changed) definition.afterDecode?.call(component);
    return changed;
  }

  static bool _same(Object? a, Object? b) {
    if (identical(a, b) || a == b) return true;
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry(:key, :value) in a.entries) {
        if (!b.containsKey(key) || !_same(value, b[key])) return false;
      }
      return true;
    }
    return false;
  }
}

/// [EntityState.of] taken in as little time as it can be: the values only.
/// [toJson] puts them in order, which costs more and can wait until the
/// game has gone on. A JSON encoder calls it by itself.
@internal
final class EntityShot {
  /// [entity] as it is, called [id] in its saved game.
  EntityShot.of(World world, Entity entity, {this.id, this.also})
    : name = entity.name,
      enabled = entity.isActive {
    final codecs = world.context.definitions;
    for (final c in entity.components) {
      if (c is ParentComponent || c is ChildrenComponent) continue;
      final codec = codecs.forComponent(c);
      if (codec == null) continue; // Runtime only.
      _parts.add(codec);
      if (codec is ComponentDefinition) {
        final fields = codec.fields;
        for (var i = 0; i < fields.length; i++) {
          final value = fields[i].encodeFrom(c);
          // A place is a new list each time; another may be the component's.
          _parts.add(
            value is! List && value is! Map ||
                    identical(fields[i].kind, FieldTypes.vector3)
                ? value
                : EntityState.detached(value),
          );
        }
      } else {
        _parts.add(EntityState.detached(codec.encodeAny(c)));
      }
      if (c is SavesState) {
        final state = (c as SavesState).saveState();
        if (state != null) {
          (_states ??= {})[codec.type] = EntityState.detached(state);
        }
      }
    }
    final origin = world.floatingOrigin.offset;
    if (origin.x != 0 || origin.y != 0 || origin.z != 0) {
      _origin = Vector3.copy(origin);
    }
  }

  /// Its save ID and its name; null for none.
  final String? id, name;

  /// Whether it was switched on.
  final bool enabled;

  /// What else is to be kept of it.
  final Map<String, dynamic>? also;

  /// Each component's codec, then its fields' values (all of its JSON for
  /// one without a definition).
  final List<Object?> _parts = [];
  Map<String, dynamic>? _states;
  Vector3? _origin;

  /// It as JSON values.
  Map<String, dynamic> toJson() {
    final components = <Object?>[];
    for (var i = 0; i < _parts.length;) {
      final codec = _parts[i++]! as ComponentCodec;
      if (codec is! ComponentDefinition) {
        components.add(_parts[i++]);
        continue;
      }
      components.add({
        'type': codec.type,
        'fields': {for (final f in codec.fields) f.name: _parts[i++]},
      });
    }
    return {
      'id': ?id,
      'name': ?name,
      'components': components,
      'enabled': enabled,
      'state': ?_states,
      if (_origin case final o?) 'origin': [o.x, o.y, o.z],
      ...?also,
    };
  }
}
