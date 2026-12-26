/// 3-D for just_game_engine: graphics drawn by just_graphics_engine on
/// Flutter GPU (WebGL 2 on the web), and physics simulated by Jolt through
/// just_physics_engine.
///
/// Give the engine the services a game uses:
/// `EngineConfig(services: [Graphics3D(), Physics3D()])`. A game without
/// them is 2-D only: no GPU device, no shaders, no Jolt — and the code here
/// is dropped from its build.
///
/// Graphics:
/// - [Graphics3D], the service that saves, loads and draws the components.
/// - Components: [ModelComponent], [AnimationPlayerComponent] and
///   [Socket3DComponent]; lights ([Light3DComponent], [EnvironmentComponent]);
///   [MaterialOverrides3DComponent]; and the shapes ([Primitive3DComponent]:
///   [Cube3DComponent] to [Polygon3DComponent]). Plain data, so scenes
///   holding them load everywhere, the web included.
/// - [Graphics3DSceneRenderer], which draws the world from the engine's
///   camera; [Graphics3DModels], the loaded models; [Material3DLibrary], the
///   material files; [Animation3DSystem], which plays clips.
/// - What a game names of just_graphics_engine: the renderer
///   ([Renderer3D], [Render3DScene], [Render3DView], [Scene3DView]), its
///   settings, model and material data, mesh building, and the GPU device
///   and resources the engine hands out. The renderer's plumbing stays in
///   that package.
///
/// Physics:
/// - [Physics3D], the service that saves, loads and simulates the
///   components on Jolt Physics.
/// - Components: [RigidBody3DComponent], [Collider3DComponent],
///   [CharacterBody3DComponent], and the joints [FixedJoint3DComponent],
///   [PointJoint3DComponent], [HingeJoint3DComponent],
///   [SliderJoint3DComponent], [DistanceJoint3DComponent],
///   [SixDofJoint3DComponent]; and cars: [WheeledVehicle3DComponent], drawn
///   with [VehicleWheel3DComponent]s.
/// - [Physics3DSystem], which steps the world, and its events on the
///   world's bus: [CollisionEnter3DEvent], [CollisionStay3DEvent],
///   [CollisionExit3DEvent], [SensorEnter3DEvent], [SensorExit3DEvent].
/// - [Physics3DQueries]: rays, sweeps and overlaps answered in entities.
/// - just_physics_engine's 3-D side: [Physics3DEngine], [Physics3DWorld],
///   shapes, settings and results.
///
/// Units are metres; +Y is down, like the rest of the engine, so gravity is
/// (0, +9.81, 0).
library;

// What a game names through the engine — and the math types the 3-D API
// takes, as the main library exports them; the renderer's plumbing
// (pipelines, GPU commands, cooking, test doubles) is left in
// just_graphics_engine.
export 'package:just_graphics_engine/just_graphics_engine.dart'
    show
        Aabb3,
        AlphaMode,
        AnimationChannelData,
        AnimationClip,
        AnimationData,
        AnimationInterpolation,
        AnimationPath,
        AnimationSamplerData,
        BatchLod,
        BloomSettings,
        ContactShadeSettings,
        Directional3DLight,
        DynamicResolution,
        Environment,
        EnvironmentMapData,
        Frustum,
        GpuCostReport,
        GpuDevice,
        GpuEnvironmentMap,
        GpuImpostor,
        GpuMaterial,
        GpuModel,
        GpuPartCost,
        GpuPrimitive,
        GpuTexture,
        ImpostorSettings,
        ImpostorSlot,
        InstanceBatch,
        LevelImage,
        Light3DData,
        Light3DKind,
        LightSettings3D,
        LightShadowSettings,
        LodGroup,
        LodLevelSettings,
        LodSettings3D,
        LodTransition,
        ModelLodBuilder,
        ModelLodInfo,
        ModelLodSettings,
        PrimitiveLod,
        Material3DData,
        Material3DOverride,
        Matrix4,
        Matrix4Transforms,
        MeshBuilder,
        MeshData,
        MeshInstance,
        ModelClipSet,
        ModelData,
        ModelFetch,
        ModelImportSettings,
        ModelUploader,
        OccluderMesh,
        HlodCluster,
        PackedImage,
        RgbaImage,
        ImageData,
        NodeData,
        CookedModel,
        OcclusionCuller,
        OcclusionSettings3D,
        AabbTree,
        Plane,
        PostSettings3D,
        Pose,
        PrimitiveData,
        Punctual3DLight,
        Quaternion,
        Ray3D,
        Render3DScene,
        Render3DStats,
        Render3DView,
        Render3DViewMode,
        Renderer3D,
        SamplerData,
        Scene3DFrameCallback,
        Scene3DView,
        ShadowFilter,
        ShadowSettings,
        Shape3DMesh,
        Shape3DUv,
        SkeletonTopology,
        TextureCompression,
        TextureData,
        TextureImportSettings,
        TextureRef,
        UvMode,
        Vector2,
        Vector3,
        WaterSurface,
        WaterWave,
        createGpuDevice,
        kSkinFloats,
        kVertexFloats,
        loadModelData,
        decodeImage,
        modelClipNamesOf,
        TemporalSettings,
        writeAnimationGlb;
export 'package:just_physics_engine/physics_3d.dart'
    show
        Body3DSettings,
        Body3DType,
        Box3DShape,
        Capsule3DShape,
        Character3DContact,
        Character3DContacts,
        Character3DSettings,
        Character3DState,
        Compound3DShape,
        ConvexHull3DShape,
        Cylinder3DShape,
        Ground3DState,
        HeightField3DShape,
        Joint3DKind,
        Joint3DSettings,
        JoltPhysicsEngine,
        Mesh3DShape,
        Motion3DQuality,
        Motor3DState,
        Physics3DEngine,
        Physics3DEvent,
        Physics3DEventType,
        Physics3DEvents,
        Physics3DUnsupportedError,
        Physics3DWorld,
        Physics3DWorldSettings,
        Query3DFilter,
        Query3DHit,
        Shape3D,
        SixDofAxis3DMode,
        Sphere3DShape,
        Transformed3DShape;

// The 3-D material files' format, which the 3-D material library reads.
export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        Material3DAlpha,
        MaterialChain,
        Material3DFile,
        Material3DKind,
        Material3DUv;

// The decal file (`*.decal.json`), and the built-in decals.
export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show DecalFile;
export 'package:just_graphics_engine/assets.dart'
    show DecalSprite, DecalSprites;
// The particle effect file (`*.particles.json`) and its parts.
export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        ParticleBlend,
        ParticleBurst,
        ParticleCollisionMode,
        ParticleCollisionSpec,
        ParticleCurve,
        ParticleEffectFile,
        ParticleEmitterSpec,
        ParticleFacing,
        ParticleGradient,
        ParticleLightSpec,
        ParticleMeshSpec,
        ParticleNoiseSpec,
        ParticleQualityLevel,
        ParticleRange,
        ParticleRenderSpec,
        ParticleShapeKind,
        ParticleShapeSpec,
        ParticleSheetMode,
        ParticleSheetSpec,
        ParticleSpace,
        ParticleSubEmitterSpec,
        ParticleSubEmitterTrigger,
        ParticleTrailSpec;
export 'package:just_graphics_engine/assets.dart'
    show ParticleMesh, ParticleSprite, ParticleSprites;

export 'src/graphics/graphics_3d/animation_3d_system.dart';
export 'src/graphics/graphics_3d/graphics_3d.dart';
export 'src/graphics/graphics_3d/lod_3d_component.dart';
export 'src/graphics/graphics_3d/occluder_3d_component.dart';
export 'src/graphics/graphics_3d/hlod_3d_component.dart';
export 'src/graphics/graphics_3d/hlod_members.dart';
export 'src/graphics/graphics_3d/spatial/aabb_tree_spatial_index.dart';
export 'src/graphics/graphics_3d/model_components.dart';
export 'src/graphics/graphics_3d/root_motion.dart' show RootBone, rootSpeedOf;
export 'src/graphics/graphics_3d/root_motion_system.dart';
export 'src/graphics/graphics_3d/graphics_3d_definitions.dart';
export 'src/graphics/graphics_3d/graphics_3d_models.dart';
export 'src/graphics/graphics_3d/graphics_3d_scene_renderer.dart';
export 'src/graphics/graphics_3d/graphics_3d_shapes.dart';
export 'src/graphics/graphics_3d/finish/finish_3d_definitions.dart';
export 'src/graphics/graphics_3d/finish/post_process_volume_component.dart';
export 'src/graphics/graphics_3d/finish/post_process_volumes.dart';
export 'src/graphics/graphics_3d/lighting/environment_component.dart';
export 'src/graphics/graphics_3d/lighting/light_3d_component.dart';
export 'src/graphics/graphics_3d/lighting/lighting_3d_definitions.dart';
export 'src/graphics/graphics_3d/materials/linear_color.dart';
export 'src/graphics/graphics_3d/materials/material_3d_definitions.dart';
export 'src/graphics/graphics_3d/materials/material_3d_library.dart';
export 'src/graphics/graphics_3d/materials/material_3d_overrides_field_type.dart';
export 'src/graphics/graphics_3d/materials/material_overrides_3d_component.dart';
export 'src/graphics/graphics_3d/decals/decal_3d_component.dart';
export 'src/graphics/graphics_3d/decals/decal_cutter.dart';
export 'src/graphics/graphics_3d/decals/decal_files_3d.dart';
export 'src/graphics/graphics_3d/decals/decals_3d.dart';
export 'src/graphics/graphics_3d/decals/decals_3d_definitions.dart';
export 'src/graphics/graphics_3d/material_slots.dart';
export 'src/graphics/graphics_3d/particles/particle_effect_3d_component.dart';
export 'src/graphics/graphics_3d/particles/particle_effects_3d.dart';
export 'src/graphics/graphics_3d/particles/particle_meshes_3d.dart';
export 'src/graphics/graphics_3d/particles/particle_textures_3d.dart';
export 'src/graphics/graphics_3d/particles/particles_3d.dart';
export 'src/graphics/graphics_3d/particles/particles_3d_definitions.dart';
export 'src/graphics/graphics_3d/outdoors/outdoor_components.dart';
export 'src/graphics/graphics_3d/outdoors/outdoors_3d.dart';
export 'src/graphics/graphics_3d/outdoors/outdoors_3d_definitions.dart';
export 'src/graphics/graphics_3d/outdoors/sun_path.dart';
export 'src/graphics/graphics_3d/outdoors/weather_look.dart';
export 'src/graphics/graphics_3d/render_providers.dart';
export 'src/graphics/graphics_3d/shapes/primitive_3d_component.dart'
    hide ShapeValues;
export 'src/graphics/graphics_3d/shapes/shape_3d_components.dart';
export 'src/graphics/graphics_3d/shapes/shape_3d_definitions.dart';
export 'src/graphics/graphics_3d/skeletal_animation_target.dart';
export 'src/graphics/graphics_3d/skeletal_clip_track.dart';
export 'src/graphics/graphics_3d/skeleton/bone_masks_3d.dart';
export 'src/graphics/graphics_3d/skeleton/clip_sources_3d.dart';
export 'src/graphics/graphics_3d/skeleton/ik_3d_components.dart';
export 'src/graphics/graphics_3d/skeleton/ik_3d_modifiers.dart';
export 'src/graphics/graphics_3d/skeleton/mirror_3d.dart';
export 'src/graphics/graphics_3d/skeleton/morph_targets_3d_component.dart';
export 'src/graphics/graphics_3d/skeleton/morph_targets_3d_modifier.dart';
export 'src/graphics/graphics_3d/skeleton/pose_modifier_3d.dart';
export 'src/graphics/graphics_3d/skeleton/pose_modifiers_3d_system.dart';
export 'src/graphics/graphics_3d/skeleton/ragdoll_3d_component.dart';
export 'src/graphics/graphics_3d/skeleton/ragdoll_3d_modifier.dart';
export 'src/graphics/graphics_3d/skeleton/retarget_3d.dart';
export 'src/graphics/graphics_3d/skeleton/rig_binding.dart';
export 'src/graphics/graphics_3d/skeleton/skeleton_3d_definitions.dart';
export 'src/graphics/graphics_3d/skeleton/skeletons_3d.dart';
export 'src/graphics/graphics_3d/skeleton/spring_bones_3d_component.dart';
export 'src/graphics/graphics_3d/skeleton/spring_bones_3d_modifier.dart';

export 'src/physics/physics_3d/camera_collision_3d_component.dart';
export 'src/physics/physics_3d/character_root_motion.dart';
export 'src/physics/physics_3d/collider_3d_shapes.dart';
export 'src/physics/physics_3d/physics_3d.dart';
export 'src/physics/physics_3d/physics_3d_components.dart';
export 'src/physics/physics_3d/physics_3d_definitions.dart';
export 'src/physics/physics_3d/physics_3d_events.dart';
export 'src/physics/physics_3d/physics_3d_ground_probe.dart';
export 'src/physics/physics_3d/physics_3d_queries.dart';
export 'src/physics/physics_3d/physics_3d_ragdolls.dart';
export 'src/physics/physics_3d/physics_3d_system.dart';
export 'src/physics/physics_3d/vehicle_3d_components.dart';
