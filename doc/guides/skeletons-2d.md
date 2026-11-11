# 2D skeletons

_Graphics_ · Draw characters made of parts on bones from a .skeleton2d.json, play their clips with the animator, bend parts with meshes, and add IK, springs, hitboxes and ragdolls.

A 2D skeleton is a character made of parts, each an atlas region, hung on bones. You animate the bones, not the pictures. Because one set of parts makes every pose, the character blends between clips and limits a clip to part of its body. It also reaches for things with IK and falls limp as a ragdoll. A sprite sheet can't do any of that.

Bones are data, not entities. A whole character is one `Skeleton2DComponent` on one entity, drawn in one pass.

## The file

A `.skeleton2d.json` (`Skeleton2DFile`) holds:

- **`bones`**, parents first. Each has a place, a turn, a scale, a shear and a length. Turns are clockwise on screen and +Y points down, like the engine's 2D world.
- **`slots`**, in draw order. A slot sits on a bone and shows one part at a time, with a tint and a blend mode.
- **`skins`**, each a set of parts by slot. A part (`Attachment2D`) is one of:
  - a **region**: an atlas rectangle;
  - a **mesh**: the region cut into triangles whose points bones hold. This is a part that bends.
  - a **box**: an outline nothing draws, used as a hitbox.
  A region can also be a flip-book that shows `sequence` frames at `fps`.
- **`groups`**, named sets of bones that bone masks use.
- **`ik`**: one bone aiming at a target bone, or two bones bending to reach it.
- **`mirror`**: left and right twins.
- **`clips`**. A clip keys bone channels (`rotate`, `x`, `y`, `scaleX`, `scaleY`, shears) with linear, stepped or Bézier easing. It can also key each slot's part and tint, IK mixes, the draw order, and events.

Rig Studio (`just_rig_editor`) makes these files:

- **Rig mode** places bones and parts, makes parts bendable and paints their weights.
- **Animate mode** keys clips on a dope sheet.

## Drawing and playing

```dart
world.createEntityWithComponents([
  TransformComponent(position: Vector3(200, 300, 0)),
  Skeleton2DComponent(
    skeleton: 'assets/skeletons/goblin.skeleton2d.json',
    clip: 'idle',   // played when no animator plays it
    scale: 2,       // skeleton pixels to a world unit
    pixelArt: true,
  ),
  AnimatorComponent(graphPath: 'assets/animators/goblin.animator.json', faceVelocity: true),
]);
```

`Skeleton2DSystem` is one of the engine's default systems. It reads each file and its atlas once (`context.skeletons2D`), then poses the skeleton every fixed step. Drawing happens between the last two steps.

An animator plays the skeleton's clips like any others:

- **Blend trees** keep their clips in step.
- **Layers** play through masks. A mask lists bones, or names a `.bonemask.json` whose groups are the skeleton's `groups`.
- **Additive layers** add a flinch over whatever is playing.
- **Mirroring.** A clip name ending `~mirror` plays the clip on the twin bones.
- **Events.** Clip events arrive as `Skeleton2DEvent`s:

```dart
world.events.on<Skeleton2DEvent>((e) {
  if (e.name == 'hit') swingLanded(e.entity);
});
```

A character that faces its velocity turns its skeleton around (`faceVelocity`).

## Parts

- **Bending.** A mesh part's points can be held by up to four bones each. They are skinned on the CPU and drawn in the same batches as stiff parts.
- **Skins worn together.** `skin: 'goblin, red hat'` wears both skins; where they overlap, the later one's parts win.
- **Swaps from the game.** `instance.setAttachment('weapon', 'sword')` shows a part whatever the clips say. Passing `null` gives control back to the clips.
- **Draw order.** A clip can key it, so a hand passes behind the body and back.
- **Sockets.** `Socket2DComponent(bone: 'hand.R')` on a child entity keeps it on a bone: a sword, a torch, a hitbox collider.

## Hitboxes

Box parts are outlines that the game reads. `skeletonBoxes2D(entity)` returns each one shown now, by slot, as points in the world. It follows the animation and mirrors with the skeleton.

```dart
for (final MapEntry(key: slot, value: box) in skeletonBoxes2D(goblin).entries) {
  if (boxContains2D(box, playerFeet)) hurt(player, by: slot);
}
```

## IK and springs from gameplay

These run after the clips and the file's own IK. Each is one component per job, on the skeleton's entity or on one below it.

| Component | What it does |
|---|---|
| `TwoBoneIK2DComponent` | A limb (`bone`: its last bone) reaches `target`, by default the entity holding the component. |
| `ChainIK2DComponent` | A tail or tentacle from `rootBone` to `tipBone` follows `target` (CCD). |
| `LookAt2DComponent` | `bones` (spine first) share a turn toward `target`, never more than `clampDegrees`. |
| `FootPlacement2DComponent` | `feet` rest on the ground a 2D ray finds, and the `hips` drop over a dip. Needs 2D physics. |
| `SpringBones2DComponent` | Chains that lag, swing and spring back as the skeleton moves, such as ears or hair. They start over after a teleport. |

Each takes `weight` and `weightParam`, an animator parameter to read the weight from. The IK components also take an `order`.

## Ragdolls

A `Ragdoll2DComponent` creates nothing until the skeleton goes limp:

```dart
goblin.getComponent<Ragdoll2DComponent>()!.goLimp(impulse: const Offset(240, -320));
// … later
goblin.getComponent<Ragdoll2DComponent>()!.recover();
```

**Going limp** makes each bone a capsule body, joined to the body above it by a hinge that bends no more than `limitDegrees`. The bodies are one collision group, so they never hit each other. They start moving the way the bones were moving, and the pose blends in from them. Meanwhile the entity's own physics body rests.

**`recover()`** does three things:

1. moves the entity to where the body lies;
2. removes the bodies;
3. blends back to the clips over `getUpSeconds`, firing `recoverTrigger` if you set one.

Ragdolls are smooth on Box2D. The pure-Dart backend, which runs on the web, has soft hinges that let a ragdoll sag.

`HingeJoint2DComponent` is the same joint as a component, for anything that turns about a point: a door, a pendulum, a swinging sign. Its limits are in degrees, and it can have a motor.

## Cost

Thirty skeletons of 40 bones, each with 300 bending points, cost about 0.25 ms to step and 1.2 ms to draw per frame on a desktop. `test/perf/skeleton_2d_perf_test.dart` measures this. Each skeleton is one draw call per atlas page and blend mode.
