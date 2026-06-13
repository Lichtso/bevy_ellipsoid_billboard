//! This example demonstrates ellipsoid billboards.

#[path = "camera_controller.rs"]
mod camera_controller;

use bevy::{
    animation::{AnimatedBy, AnimationTargetId, animated_field},
    camera::{primitives::Aabb, visibility::NoAutoAabb},
    prelude::*,
};
use bevy_ellipsoid_billboard::{
    ELLIPSOID_BILLBOARD_MESH, EllipsoidBillboardMaterial, EllipsoidBillboardPlugin,
};
use camera_controller::{CameraController, CameraControllerPlugin};
use std::f32::consts::PI;

fn main() {
    App::new()
        .add_plugins((
            DefaultPlugins,
            CameraControllerPlugin,
            MaterialPlugin::<EllipsoidBillboardMaterial>::default(),
            EllipsoidBillboardPlugin::<EllipsoidBillboardMaterial>::default(),
        ))
        .add_systems(Startup, setup)
        .run();
}

fn setup(
    mut commands: Commands,
    mut meshes: ResMut<Assets<Mesh>>,
    mut materials: ResMut<Assets<StandardMaterial>>,
    mut ellipsoid_billboard_materials: ResMut<Assets<EllipsoidBillboardMaterial>>,
    mut animation_clips: ResMut<Assets<AnimationClip>>,
    mut animation_graphs: ResMut<Assets<AnimationGraph>>,
) {
    commands.spawn((
        CameraController::default(),
        Camera3d::default(),
        /*Projection::from(OrthographicProjection {
            scaling_mode: bevy::render::camera::ScalingMode::FixedVertical {
                viewport_height: 5.0,
            },
            ..OrthographicProjection::default_3d()
        }),*/
        Transform::from_xyz(0., 1.5, 6.).looking_at(Vec3::ZERO, Vec3::Y),
    ));

    if true {
        commands.spawn((
            PointLight {
                shadow_maps_enabled: true,
                shadow_depth_bias: 0.01,
                shadow_normal_bias: 2.0,
                shadow_map_near_z: 1.0,
                ..default()
            },
            Transform::from_xyz(2.0, 4.0, 2.0),
        ));
    } else {
        commands.spawn((
            DirectionalLight {
                shadow_maps_enabled: true,
                shadow_depth_bias: 0.01,
                shadow_normal_bias: 2.0,
                ..default()
            },
            Transform::from_xyz(2.0, 4.0, 2.0).looking_at(Vec3::ZERO, Vec3::Y),
        ));
    }

    commands.spawn((
        Mesh3d(meshes.add(Plane3d::default().mesh().size(5.0, 5.0))),
        Transform::default(),
        MeshMaterial3d(materials.add(Color::srgb(0.3, 0.5, 0.3))),
    ));

    commands.spawn((
        Mesh3d(meshes.add(Cuboid::new(0.5, 0.5, 0.5).mesh())),
        Transform::from_xyz(0.75, 1.0, 0.75),
        MeshMaterial3d(materials.add(Color::srgb(0.5, 0.3, 0.3))),
    ));

    let ellipsoid_billboard_name = Name::new("ellipsoid_billboard");
    let mut animation_clip = AnimationClip::default();
    animation_clip.add_curve_to_target(
        AnimationTargetId::from_name(&ellipsoid_billboard_name),
        AnimatableCurve::new(
            animated_field!(Transform::rotation),
            UnevenSampleAutoCurve::new([0.0, 2.0, 4.0, 6.0].into_iter().zip([
                Quat::IDENTITY,
                Quat::from_axis_angle(Vec3::Y, PI * 2.0 / 3.0),
                Quat::from_axis_angle(Vec3::Y, PI * 4.0 / 3.0),
                Quat::IDENTITY,
            ]))
            .unwrap(),
        ),
    );
    let (animation_graph, animation_index) =
        AnimationGraph::from_clip(animation_clips.add(animation_clip));
    let mut player = AnimationPlayer::default();
    player.play(animation_index).repeat();

    let ellipsoid_billboard_entity = commands
        .spawn((
            Mesh3d(ELLIPSOID_BILLBOARD_MESH),
            MeshMaterial3d(ellipsoid_billboard_materials.add(EllipsoidBillboardMaterial {})),
            Transform::from_xyz(0.0, 1.0, 0.0).with_scale(Vec3::new(0.5, 1.0, 1.5)),
            NoAutoAabb,
            Aabb {
                center: Vec3A::ZERO,
                half_extents: Vec3A::splat(1.0),
            },
            ellipsoid_billboard_name.clone(),
            AnimationGraphHandle(animation_graphs.add(animation_graph)),
            player,
        ))
        .observe(|_pointer_move: On<Pointer<Move>>| {})
        .id();
    commands.entity(ellipsoid_billboard_entity).insert((
        AnimationTargetId::from_name(&ellipsoid_billboard_name),
        AnimatedBy(ellipsoid_billboard_entity),
    ));
}
