# 3D skeletons

_Graphics_ · Share clips between models with retargeting, play layers through bone masks, and add IK, spring bones, face shapes, sockets and ragdolls to a skinned 3D model.

A skinned glTF model plays the clips it was exported with ([3D graphics](/docs/graphics-3d)). This page covers what goes on top of that:

- clips taken from other models;
- layers limited to parts of the body;
- poses changed after the clips by IK, springs and ragdolls.

The [Rig Studio](https://asset.justunknown.com) editor plugin (`just_rig_editor`) makes the files this page mentions. They are plain JSON, so you can also write them by hand.

## Rigs

A model's rig sits beside it as `<model>.rig.json` (`RigFile`). It holds:

- `humanoid`: which of the model's nodes is which humanoid bone. The names are VRM 1.0's: `hips`, `spine`, `leftUpperArm`, `rightFoot` and so on.
- `chains`: named runs of bones, such as a tail or a wing, used to retarget rigs that aren't humanoid.
- `mirror`: left and right twins, where the names don't make them clear.
- `springs` and `colliders`: spring bones and the balls they stay out of.
- `expressions`: named sets of face-shape weights.
- `base`: another rig to inherit from.

A model with no rig file is mapped from its node names the first time it plays. Mixamo, Unreal (Manny and MetaHuman), VRoid, Unity, Rigify and Blender `.L/.R` names are recognised. If a required bone is missing, the engine says so once.

## Clips from other models

An animator state can play any model's clip. Name it as `<model path>#<clip>`, for example `assets/anims/mannequin.glb#walk`. Add `~mirror` to the end to play it left-for-right.

```json
{ "name": "walk", "clip": "assets/anims/mannequin.glb#walk" }
```

The clip is retargeted once, when it loads, into the playing model's own bones. After that, fades, blends, layers and root motion treat it like any other clip. Retargeting tries three ways, in order:

1. **Same bones.** If both skeletons have the same bones, the channels move straight across.
2. **Humanoid.** The rest-pose difference is carried in world space, and the hips are moved by the ratio of the two hip heights.
3. **Chains.** Chains are matched by name. A chain marked `ik` keeps its end planted.

The animator holds a state back until its clips, masks and rig have loaded, so nothing flashes a T-pose.

## Bone masks

An animator layer, or an action, can play through a mask. You can list the bones inline (`AnimatorMask(bones: [...])`) or name a `.bonemask.json` file (`AnimatorMask(asset: ...)`). A mask file (`BoneMaskFile`) has:

- **Entries.** Each entry is a bone or a humanoid body part (`body`, `head`, `leftArm`, `rightLeg`), with a `weight`. It can also say whether the weight carries down the bone's children (`recursive`), and over how many bones it fades out (`blendDepth`). Later entries win.
- **`space`.** `mesh` blends the layer in the model's space, so an aim stays on target while the hips sway. `local` blends each bone in its own space.

```dart
const upper = AnimatorLayer(
  name: 'Upper body',
  mask: AnimatorMask(asset: 'assets/masks/upper_body.bonemask.json', meshSpace: true),
);
```

A layer whose mask hasn't loaded yet plays at weight 0.

## IK and other pose changes

Pose modifiers run after the clips. Each one is a component on the model's entity, or on an entity below it, so one character can carry several. `PoseModifiers3DSystem` runs them in this order:

1. look-at;
2. feet;
3. limbs and chains, in `order`;
4. the ragdoll;
5. springs.

| Component | What it does |
|---|---|
| `TwoBoneIK3DComponent` | A limb (`bone`: its last bone) reaches `target`. A child entity's own transform can be the goal. `pole` aims the knee or elbow. With `rotationWeight` the last bone turns as the target does: a target with a `Socket3DComponent` on a node gives the bone that node's frame (a hand on a grip). |
| `ChainIK3DComponent` | A chain from `rootBone` to `tipBone` follows `target`, solved with FABRIK or CCD. |
| `LookAt3DComponent` | `bones` (spine first) share a turn toward `target`, never more than `clampDegrees`. |
| `FootPlacement3DComponent` | Feet rest on the ground below them, and the pelvis drops to reach. A foot or toes that two blended clips leave under the ground are lifted out of it at once. Needs 3D physics. |
| `SpringBones3DComponent` | The rig's `springs` swing as the model moves, kept out of its `colliders`. |
| `MorphTargets3DComponent` | Sets face shapes by weight, by an expression from the rig, or from animator parameters. |
| `Ragdoll3DComponent` | `goLimp(impulse:)` turns the body into Jolt ragdoll parts, feet included, whose knees and elbows bend one way only; `recover()` gets it up again. Needs `Physics3D` on Jolt. |
| `Socket3DComponent` | Keeps a child entity on a bone (`node`): a sword in a hand. |

Most of them also take:

- `weight`, the amount that shows (0 to 1);
- `weightParam`, an animator parameter to read the weight from each step.

```dart
final hero = world.createEntityWithComponents([
  TransformComponent(),
  ModelComponent(model: 'assets/models/hero.glb'),
  AnimatorComponent(graphPath: 'assets/animators/hero.animator.json'),
  FootPlacement3DComponent(),
  LookAt3DComponent(
    bones: ['spine', 'neck', 'head'],
    target: const EntityTarget.name('Dummy'),
  ),
]);
// A hand reaching a lever: the goal is a child entity the game moves.
world.createEntityWithComponents([
  TransformComponent(),
  ParentComponent(parentId: hero.id),
  TwoBoneIK3DComponent(bone: 'rightHand'),
]);
```

Runtime state never touches saved fields. That covers IK goals, spring tips, a ragdoll's bodies and `weightsNow`, so a scene saved during play is the scene you authored.

## Renamed in 2.1

The 3D socket is now `Socket3DComponent`, the twin of `Socket2DComponent`. Scenes saved with the old `SocketComponent` name still load.
