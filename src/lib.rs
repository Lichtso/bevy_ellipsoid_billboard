use bevy::{
    asset::{load_internal_asset, uuid_handle},
    camera::visibility::RenderLayers,
    picking::{
        PickingSystems,
        backend::{HitData, PointerHits, ray::RayMap},
        mesh_picking::ray_cast::{MeshRayCast, MeshRayCastSettings, RayCastVisibility},
    },
    // math::FloatOrd,
    prelude::*,
    reflect::TypePath,
    render::render_resource::AsBindGroup,
    shader::ShaderRef,
};

pub fn ray_ellipsoid_intersection(
    ray: Ray3d,
    ellipsoid_inverse_scale_and_rotation: &Mat3A,
    ellipsoid_translation: &Vec3A,
) -> Option<(f32, Vec3A, Vec3A)> {
    let o =
        *ellipsoid_inverse_scale_and_rotation * (Vec3A::from(ray.origin) - ellipsoid_translation);
    let mut r = *ellipsoid_inverse_scale_and_rotation * Vec3A::from(ray.direction.as_vec3());
    let a = r.dot(r);
    let b = -r.dot(o);
    let c = o.dot(o) - 1.0;
    let mut d = (b * b) - a * c;
    if d < 0.0 || b - d < 0.0 {
        return None;
    }
    d = d.sqrt();
    r = r / a;
    let cartesian = o + r * (b - d);
    let world_normal = (ellipsoid_inverse_scale_and_rotation.transpose() * cartesian).normalize();
    return Some((b - d, cartesian, world_normal));
}

const ELLIPSOID_BILLBOARD_SHADER_LIB: Handle<Shader> =
    uuid_handle!("a40c9971-a896-47fd-973d-de6bd6f5174e");

#[derive(Asset, TypePath, AsBindGroup, Debug, Clone)]
#[bind_group_data(EllipsoidBillboardMaterialKey)]
pub struct EllipsoidBillboardMaterial {}

impl Material for EllipsoidBillboardMaterial {
    fn vertex_shader() -> ShaderRef {
        ELLIPSOID_BILLBOARD_SHADER_LIB.into()
    }

    fn fragment_shader() -> ShaderRef {
        ELLIPSOID_BILLBOARD_SHADER_LIB.into()
    }

    fn prepass_vertex_shader() -> ShaderRef {
        ELLIPSOID_BILLBOARD_SHADER_LIB.into()
    }

    fn prepass_fragment_shader() -> ShaderRef {
        ELLIPSOID_BILLBOARD_SHADER_LIB.into()
    }

    #[inline]
    fn alpha_mode(&self) -> AlphaMode {
        // Workaround to force MeshPipelineKey::MAY_DISCARD
        AlphaMode::AlphaToCoverage
    }
}

#[derive(Eq, PartialEq, Hash, Clone)]
pub struct EllipsoidBillboardMaterialKey {}

impl From<&EllipsoidBillboardMaterial> for EllipsoidBillboardMaterialKey {
    fn from(_material: &EllipsoidBillboardMaterial) -> Self {
        Self {}
    }
}

pub struct EllipsoidBillboardPlugin<M: Material> {
    _marker: core::marker::PhantomData<M>,
}

impl<M: Material> Default for EllipsoidBillboardPlugin<M> {
    fn default() -> Self {
        Self {
            _marker: core::marker::PhantomData::<M>::default(),
        }
    }
}

impl<M: Material> Plugin for EllipsoidBillboardPlugin<M> {
    fn build(&self, app: &mut App) {
        app.add_systems(Startup, setup)
            .add_systems(PreUpdate, update_hits::<M>.in_set(PickingSystems::Backend));
        load_internal_asset!(
            app,
            ELLIPSOID_BILLBOARD_SHADER_LIB,
            "../assets/ellipsoid_billboard.wgsl",
            Shader::from_wgsl
        );
    }
}

pub const ELLIPSOID_BILLBOARD_MESH: Handle<Mesh> =
    uuid_handle!("e5aafdec-69fe-4665-ab05-bca6a7558ee9");

fn setup(mut meshes: ResMut<Assets<Mesh>>) {
    meshes
        .insert(
            ELLIPSOID_BILLBOARD_MESH.id(),
            Plane3d::default().mesh().size(2.0, 2.0).into(),
        )
        .unwrap();
}

fn update_hits<M: Material>(
    ray_map: Res<RayMap>,
    picking_cameras: Query<(&Camera, Option<&RenderLayers>)>,
    pickables: Query<&Pickable>,
    ellipsoid_billboards: Query<(Entity, &GlobalTransform), With<MeshMaterial3d<M>>>,
    layers: Query<&RenderLayers>,
    mut ray_cast: MeshRayCast,
    mut output: MessageWriter<PointerHits>,
) {
    for (&ray_id, &ray) in ray_map.iter() {
        let Ok((camera, cam_layers)) = picking_cameras.get(ray_id.camera) else {
            continue;
        };
        let cam_layers = cam_layers.to_owned().unwrap_or_default();
        let settings = MeshRayCastSettings {
            visibility: RayCastVisibility::VisibleInView,
            filter: &|entity| {
                if ellipsoid_billboards.get(entity).is_ok() {
                    return false;
                }
                let entity_layers = layers.get(entity).cloned().unwrap_or_default();
                let render_layers_match = cam_layers.intersects(&entity_layers);
                let is_pickable = pickables.get(entity).ok().is_none_or(|p| p.is_hoverable);
                render_layers_match && is_pickable
            },
            early_exit_test: &|entity_hit| {
                pickables
                    .get(entity_hit)
                    .is_ok_and(|pickable| pickable.should_block_lower)
            },
        };
        let mut picks = ray_cast
            .cast_ray(ray, &settings)
            .iter()
            .map(|(entity, hit)| {
                (
                    *entity,
                    HitData::new(
                        ray_id.camera,
                        hit.distance,
                        Some(hit.point),
                        Some(hit.normal),
                    ),
                )
            })
            .collect::<Vec<_>>();
        for (entity, global_transform) in ellipsoid_billboards.iter() {
            let entity_layers = layers.get(entity).cloned().unwrap_or_default();
            let render_layers_match = cam_layers.intersects(&entity_layers);
            if !render_layers_match {
                continue;
            }
            let transform = global_transform.affine();
            let Some((distance, cartesian, world_normal)) = ray_ellipsoid_intersection(
                ray,
                &transform.matrix3.inverse(),
                &transform.translation,
            ) else {
                continue;
            };
            let world_position = transform.matrix3 * cartesian + transform.translation;
            picks.push((
                entity,
                HitData::new(
                    ray_id.camera,
                    distance,
                    Some(world_position.into()),
                    Some(world_normal.into()),
                ),
            ));
        }
        // picks.sort_by_key(|(_entity, hit)| FloatOrd(hit.depth));
        if !picks.is_empty() {
            output.write(PointerHits::new(ray_id.pointer, picks, camera.order as f32));
        }
    }
}
