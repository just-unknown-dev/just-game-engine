part of 'graphics_3d_scene_renderer.dart';

/// The scene's HLOD, at run time and for the bake: its still things by
/// cell, hashed the same way both times; its baked clusters matched to
/// them, each used only while its hash is still the scene's.
extension Graphics3DSceneHlod on Graphics3DSceneRenderer {
  /// The still things HLOD may stand for, each with its cell (of
  /// [cellSize] metres), its hash and its parts: shapes and models that
  /// are not animated or skinned, not moved by a body other than a static
  /// one, opaque or cut out (not blended), visible, in the world's layer,
  /// whose `Lod3DComponent` (if any) lets them in (`hlod`). A model still
  /// loading is left out, and so is anything wider or deeper than two
  /// cells (a ground plane, a terrain): it is near wherever the camera is,
  /// and in a proxy it would make the whole region's simplification coarse.
  ///
  /// Everything about them — their bounds, their parts' places, their cells
  /// and hashes — is in true coordinates (the world's floating origin
  /// added), so a bake and a shifted world agree.
  List<HlodMember> hlodMembers({double cellSize = 32}) {
    final out = <HlodMember>[];
    final centre = Vector3.zero();
    final origin = world().floatingOrigin.offset;
    final shifted = origin.x != 0 || origin.y != 0 || origin.z != 0;
    // where an instance is, in true coordinates, as the origin is now: for a
    // shape its entity's place, whatever mesh it is drawn with
    Matrix4 placeOf(MeshInstance i, _ShapeProxy? shape) {
      final at = world().floatingOrigin.offset;
      final Matrix4 place;
      if (shape == null) {
        place = Matrix4.copy(i.world);
      } else {
        _poseOf(shape, place = Matrix4.zero());
      }
      return at.x != 0 || at.y != 0 || at.z != 0
          ? Matrix4.translationValues(at.x, at.y, at.z).multiplied(place)
          : place;
    }

    HlodMember? member(
      Entity e,
      List<MeshInstance> instances,
      void Function(HlodHash h) what, {
      String? modelPath,
      GpuModel? model,
      _ShapeProxy? shape,
    }) {
      if (instances.isEmpty) return null;
      final box = Aabb3()..setEmpty();
      final h = HlodHash();
      what(h);
      for (final i in instances) {
        if (i.primitive.data == null || i.primitive.skin != null) return null;
        if (i.material.data.alphaMode == AlphaMode.blend) return null;
        box.addBox(i.bounds);
        h
          ..material(_lookOf(i))
          ..matrix(placeOf(i, shape));
      }
      if (box.max.x - box.min.x > 2 * cellSize || box.max.z - box.min.z > 2 * cellSize) return null;
      if (shifted) {
        box
          ..min.add(origin)
          ..max.add(origin);
      }
      box.centerInto(centre);
      return HlodMember.lazy(
        entity: e,
        cx: (centre.x / cellSize).floor(),
        cz: (centre.z / cellSize).floor(),
        hash: h.value,
        bounds: box,
        instances: instances,
        // only a bake asks
        parts: () => [
          for (final i in instances)
            HlodPart(
              data: shape == null ? i.primitive.data! : shapes.dataFor(shape.shape, shape.transform.scale),
              world: placeOf(i, shape),
              material: _lookOf(i),
              gpuMaterial: i.material,
              modelPath: modelPath,
              modelMaterial: switch (model?.materials.indexOf(i.material) ?? -1) {
                < 0 => null,
                final index => index,
              },
            ),
        ],
      );
    }

    /// [f] as it was last worked out, while it still is that; else anew.
    void take(_Follower f, HlodMember? Function() work) {
      if (f.isMember(cellSize)) {
        out.add(f.member!);
        return;
      }
      final m = f.member = work();
      if (m == null) return;
      f
        ..memberCell = cellSize
        ..memberStamp = f.stamp
        ..memberLooks.clear();
      for (final i in f.drawn) {
        f.memberLooks.add(i.material);
      }
      out.add(m);
    }

    for (final p in _modelled.all) {
      final e = p.entity;
      final model = p.model;
      if (e == null || model == null || !_hlodMay(e)) continue;
      if (p.player != null || p.posed != null) continue;
      final c = p.component;
      if (!c.visible || c.shadowOnly || c.layer == Model3DLayer.viewmodel) continue;
      take(p, () => member(e, p.instances, (h) => h..text('model')..text(p.path), modelPath: p.path, model: model));
    }
    for (final p in _shaped.all) {
      final e = p.entity;
      final i = p.instance;
      if (e == null || i == null || !p.shape.visible || !_hlodMay(e)) continue;
      take(
        p,
        () => member(e, [i], (h) => h..text('shape')..text(p.shape.runtimeType.toString())..text('${p.shape.shapeKey}'), shape: p),
      );
    }
    return out;
  }

  /// Whether HLOD may stand for what [f] draws, as far as its entity says.
  bool _mayBeMember(_Follower f) {
    final e = f.entity;
    if (e == null || !_hlodMay(e)) return false;
    return f is _ShapeProxy || (f is _Proxy && f.player == null);
  }

  bool _hlodMay(Entity e) {
    if (e.hasComponent<Hlod3DComponent>()) return false;
    final lod = e.getComponent<Lod3DComponent>();
    if (lod != null && !lod.hlod) return false;
    // a body that moves (3-D physics says which)
    if (e.world?.context.movingBodies3D?.moves(e) ?? false) return false;
    return true;
  }

  /// Each cell's hash ([cellSize] metres a side) from [members]: what a
  /// cell cluster was baked against.
  static Map<(int, int), int> cellHashes(List<HlodMember> members) {
    final byCell = <(int, int), List<int>>{};
    for (final m in members) {
      (byCell[(m.cx, m.cz)] ??= []).add(m.hash);
    }
    return {for (final MapEntry(:key, :value) in byCell.entries) key: HlodHash.unordered(value)};
  }

  /// A region's hash: its cells' (those holding anything), from
  /// ([cx], [cz]) [cells] cells a side.
  static int regionHash(Map<(int, int), int> cells, int cx, int cz, int size) => HlodHash.unordered([
    for (var x = cx; x < cx + size; x++)
      for (var z = cz; z < cz + size; z++)
        if (cells[(x, z)] case final h?) _mix(h, x, z),
  ]);

  static int _mix(int h, int x, int z) {
    final m = HlodHash()
      ..integer(h)
      ..integer(x)
      ..integer(z);
    return m.value;
  }

  /// Brings the scene's HLOD clusters up to date: made again (members
  /// found, hashed, matched) when the scene, its batches, the HLOD entity
  /// or its proxies changed, or a member moved; else left as they are.
  void _syncHlod(World world) {
    Hlod3DComponent? c;
    for (final archetype in world.queryArchetypes(const [Hlod3DComponent])) {
      if (archetype.length > 0) {
        c = archetype.getColumn(Hlod3DComponent)![0] as Hlod3DComponent;
        break;
      }
    }
    final model = c == null || !c.enabled || c.model.isEmpty ? null : models.get(c.model);
    // A streamed level: cells not all loaded count as baked.
    WorldStreamingComponent? streaming;
    for (final archetype in world.queryArchetypes(const [WorldStreamingComponent])) {
      if (archetype.length > 0) {
        streaming = archetype.getColumn(WorldStreamingComponent)![0] as WorldStreamingComponent;
        break;
      }
    }
    final streamed = streaming?.state;
    _hlodLive = c != null;
    final key = (
      identityHashCode(c),
      c?.enabled,
      c?.clusters.length,
      identityHashCode(model),
      _memberVersion,
      _batches.version,
      streamed?.version,
      // shifted: its proxies and bounds move back with the world
      world.floatingOrigin.offset.x,
      world.floatingOrigin.offset.y,
      world.floatingOrigin.offset.z,
    );
    var dirty = key != _hlodKey;
    if (!dirty) {
      // a member moved (or restyled): its cell is not what was baked
      for (final (instance, revision) in _hlodWatched) {
        if (instance.boundsRevision != revision) {
          dirty = true;
          break;
        }
      }
    }
    if (!dirty) return;
    _hlodKey = key;
    _clearHlod();
    if (c == null || model == null) {
      if (c != null) {
        c
          ..clustersInUse = 0
          ..clustersStale = 0;
      }
      return;
    }
    final members = hlodMembers(cellSize: c.cellSize);
    final cells = cellHashes(members);
    if (streamed != null) {
      for (final (x, z, hash) in c.cellHashes) {
        if (!streamed.settledAt((x + 0.5) * c.cellSize, (z + 0.5) * c.cellSize, streaming!.layers)) {
          cells[(x, z)] = hash;
        }
      }
    }
    final byCell = <(int, int), List<HlodMember>>{};
    for (final m in members) {
      (byCell[(m.cx, m.cz)] ??= []).add(m);
    }
    // the static batches standing for shapes of one cell
    final batchesOf = <(int, int), List<MeshInstance>>{};
    final entityCell = <Entity, (int, int)>{
      for (final m in members) m.entity: (m.cx, m.cz),
    };
    for (final cell in _batches.cells.values) {
      final instance = cell.instance;
      if (instance == null || cell.shapes.isEmpty) continue;
      (int, int)? at;
      var one = true;
      for (final s in cell.shapes) {
        final here = s.entity == null ? null : entityCell[s.entity!];
        if (here == null || (at != null && here != at)) {
          one = false;
          break;
        }
        at = here;
      }
      if (one && at != null) (batchesOf[at] ??= []).add(instance);
    }
    // the proxies, a node each: they stay where they are
    final proxiesOf = <int, List<MeshInstance>>{};
    final origin = world.floatingOrigin.offset;
    final back = Vector3(-origin.x, -origin.y, -origin.z);
    // a cluster's bounds, baked in true coordinates, in the world's
    Aabb3 local(Aabb3 baked) => Aabb3.copy(baked)
      ..min.add(back)
      ..max.add(back);
    for (final i in scene.addModel(model, Matrix4.translationValues(back.x, back.y, back.z), still: true)) {
      i
        ..castShadows = true
        ..occludable = true;
      (proxiesOf[i.node] ??= []).add(i);
    }
    final regions = <(int, int), HlodCluster>{};
    final usedNodes = <int>{};
    var used = 0, stale = 0;
    final n = c.regionCells;
    for (final info in c.clusters.where((i) => i.level == 2)) {
      final proxy = proxiesOf[info.node];
      if (proxy == null || regionHash(cells, info.cx, info.cz, n) != info.hash) {
        stale++;
        continue;
      }
      final inside = <MeshInstance>[
        for (var x = info.cx; x < info.cx + n; x++)
          for (var z = info.cz; z < info.cz + n; z++) ...[
            for (final m in byCell[(x, z)] ?? const <HlodMember>[]) ...m.instances,
            ...?batchesOf[(x, z)],
          ],
      ];
      regions[(info.cx, info.cz)] = HlodCluster(
        proxy: proxy,
        members: inside,
        bounds: local(info.bounds),
        screenSize: info.screenSize,
        level: 2,
        fadeSeconds: c.fadeSeconds,
      );
      usedNodes.add(info.node);
      used++;
    }
    final cellClusters = <HlodCluster>[];
    for (final info in c.clusters.where((i) => i.level == 1)) {
      final proxy = proxiesOf[info.node];
      if (proxy == null || cells[(info.cx, info.cz)] != info.hash) {
        stale++;
        continue;
      }
      final rx = (info.cx / n).floor() * n, rz = (info.cz / n).floor() * n;
      cellClusters.add(
        HlodCluster(
          proxy: proxy,
          members: [
            for (final m in byCell[(info.cx, info.cz)] ?? const <HlodMember>[]) ...m.instances,
            ...?batchesOf[(info.cx, info.cz)],
          ],
          bounds: local(info.bounds),
          screenSize: info.screenSize,
          parent: regions[(rx, rz)],
          fadeSeconds: c.fadeSeconds,
        ),
      );
      usedNodes.add(info.node);
      used++;
    }
    // proxies of clusters not used: not drawn
    for (final MapEntry(key: node, value: list) in proxiesOf.entries) {
      if (usedNodes.contains(node)) {
        _hlodProxies.addAll(list);
      } else {
        list.forEach(scene.stills.remove);
      }
    }
    // regions before their cells: each asks its parent first anyway, and
    // the cells' word on their members is the last
    scene.hlodClusters
      ..addAll(regions.values)
      ..addAll(cellClusters);
    for (final cluster in scene.hlodClusters) {
      for (final m in cluster.members) {
        // a static one says when it changes, and so do the batches
        if (!scene.stills.contains(m)) _hlodWatched.add((m, m.boundsRevision));
      }
    }
    c
      ..clustersInUse = used
      ..clustersStale = stale;
  }

  void _clearHlod() {
    _hlodProxies
      ..forEach(scene.stills.remove)
      ..clear();
    scene.hlodClusters.clear();
    _hlodWatched.clear();
  }
}
