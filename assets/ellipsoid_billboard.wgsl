#define_import_path ellipsoid_billboard
#import bevy_render::maths::mat4x4_to_mat3x3
#import bevy_pbr::{
    mesh_bindings::mesh,
    mesh_functions::get_world_from_local,
    mesh_view_bindings::view,
    pbr_functions::calculate_view,
    pbr_types::{PbrInput, pbr_input_new},
}

#ifdef PREPASS_PIPELINE
#ifdef DEFERRED_PREPASS
#import bevy_pbr::pbr_deferred_functions::deferred_gbuffer_from_pbr_input
#endif
#else
#import bevy_pbr::pbr_functions::{apply_pbr_lighting, main_pass_post_lighting_processing}
#endif

struct EllipsoidBillboardMaterial {
    padding: vec4<f32>,
};
@group(#{MATERIAL_BIND_GROUP}) @binding(0) var<uniform> material: EllipsoidBillboardMaterial;

struct Vertex {
    @builtin(instance_index) instance_index: u32,
    @location(0) position: vec3<f32>,
};

struct VertexOutput {
    @builtin(position) position: vec4<f32>,
    @location(0) @interpolate(linear) clip_position: vec4<f32>,
    @location(1) @interpolate(flat) instance_index: u32,
    @location(2) @interpolate(flat) ellipsoid_inverse_scale_and_rotation_x: vec3<f32>,
    @location(3) @interpolate(flat) ellipsoid_inverse_scale_and_rotation_y: vec3<f32>,
    @location(4) @interpolate(flat) ellipsoid_inverse_scale_and_rotation_z: vec3<f32>,
    // @location(5) @interpolate(flat) ellipse_x: vec3<f32>,
    // @location(6) @interpolate(flat) ellipse_y: vec3<f32>,
    // @location(7) @interpolate(flat) ellipse_z: vec3<f32>,
};

struct FragmentOutput {
#ifndef PREPASS_PIPELINE
    @location(0) color: vec4<f32>,
#endif
#ifdef NORMAL_PREPASS
    @location(0) normal: vec4<f32>,
#endif
#ifdef MOTION_VECTOR_PREPASS
    @location(1) motion_vector: vec2<f32>,
#endif
#ifdef DEFERRED_PREPASS
    @location(2) deferred: vec4<u32>,
    @location(3) deferred_lighting_pass_id: u32,
#endif
    @builtin(frag_depth) frag_depth: f32,
}

fn project_ellipsoid_perspective(scale_and_rotation: mat3x3<f32>, translation: vec3<f32>) -> mat3x3<f32> {
    let ray_origin = view.world_from_view[3].xyz - translation;
    let local_ray_origin = ray_origin * scale_and_rotation;
    let local_ray_origin_squared = local_ray_origin * local_ray_origin;
    let diagonal = 1.0 - local_ray_origin_squared.yxx - local_ray_origin_squared.zzy;
    let triangle = local_ray_origin.yxx * local_ray_origin.zzy;
    let transform = mat4x4_to_mat3x3(view.view_from_world) * scale_and_rotation;
    return transform * mat3x3(
        diagonal.x, triangle.z, triangle.y,
        triangle.z, diagonal.y, triangle.x,
        triangle.y, triangle.x, diagonal.z,
    ) * transpose(transform);
}

fn project_ellipsoid_orthographic(scale_and_rotation: mat3x3<f32>, ellipse_translation: vec2<f32>) -> mat3x3<f32> {
    let transform = mat4x4_to_mat3x3(view.view_from_world) * scale_and_rotation;
    let transform_squared = transform * transpose(transform);
    var T = mat3x3(
        transform_squared[2].x * transform_squared[2],
        transform_squared[2].y * transform_squared[2],
        transform_squared[2].z * transform_squared[2],
    ) - transform_squared[2].z * transform_squared;
    T[2][2] += transform_squared[2].z;
    return T;
}

/*fn project_ellipsoid_orthographic(scale_and_rotation: mat3x3<f32>, ellipse_translation: vec2<f32>) -> mat3x3<f32> {
    /*var V = mat3x3(
        1.0, 0.0, -ellipse_translation.x,
        0.0, 1.0, -ellipse_translation.y,
        0.0, 0.0, 0.0,
    ) * mat4x4_to_mat3x3(view.view_from_world);*/
    /*var V = mat3x3(
        vec3(view.view_from_world[0].xy, -dot(view.view_from_world[0].xy, ellipse_translation)),
        vec3(view.view_from_world[1].xy, -dot(view.view_from_world[1].xy, ellipse_translation)),
        vec3(view.view_from_world[2].xy, -dot(view.view_from_world[2].xy, ellipse_translation)),
    );
    var T = V * scale_and_rotation;
    T = T * transpose(T) * -1.0;
    T[2][2] += 1.0;
    return T;*/
    let a = transpose(scale_and_rotation) * mat2x3(
        view.view_from_world[0].xyz,
        view.view_from_world[1].xyz,
    );
    let b = transpose(a) * a;
    return mat3x3(
        vec3(b[0], 0.0),
        vec3(b[1], 0.0),
        vec3(0.0, 0.0, 1.0),
    ) * 0.01;
}*/

fn extract_translation_of_ellipse(M: mat3x3<f32>) -> vec2<f32> {
    const EPSILON = 0.05;
    let discriminant = M[0][0] * M[1][1] - M[0][1] * M[0][1];
    let inverse_discriminant = select(1.0 / discriminant, 0.0, discriminant < EPSILON);
    return vec2(
        M[1][1] * M[0][2] - M[0][1] * M[1][2],
        M[0][0] * M[1][2] - M[0][1] * M[0][2],
    ) * inverse_discriminant;
}

fn extract_rotation_of_ellipse(M: mat3x3<f32>) -> vec2<f32> {
    let a = M[0][0] - M[1][1] + 0.0000000000000000001;
    let b = a * a + 4.0 * M[0][1] * M[0][1];
    var c = abs(a) * inverseSqrt(b);
    c = 0.5 * select(c, -1.0, c >= 1.0);
    var j = sqrt(0.5 - c);
    var k = -sqrt(0.5 + c) * sign(M[0][1]) * sign(a);
    if(M[0][1] < 0.0 || a < 0.0) {
        k = -k;
        j = -j;
    }
    if(a < 0.0) {
        let t = j;
        j = -k;
        k = t;
    }
    return vec2(j, k);
}

fn extract_scale_of_ellipse(M: mat3x3<f32>, translation: vec2<f32>, rotation: vec2<f32>) -> vec2<f32> {
    let d = 2.0 * M[0][1] * rotation.x * rotation.y;
    let e = M[2][2] - (M[0][0] * translation.x * translation.x + M[1][1] * translation.y * translation.y + 2.0 * M[0][1] * translation.x * translation.y);
    let semi_major_axis = sqrt(abs(e / (M[0][0] * rotation.y * rotation.y + M[1][1] * rotation.x * rotation.x - d)));
    let semi_minor_axis = sqrt(abs(e / (M[0][0] * rotation.x * rotation.x + M[1][1] * rotation.y * rotation.y + d)));
    return vec2(semi_major_axis, semi_minor_axis);
}

@vertex
fn vertex(vertex: Vertex) -> VertexOutput {
    // World space
    let world_from_local = get_world_from_local(vertex.instance_index);
    let ellipsoid_inverse_scale = inverseSqrt(vec3(
        dot(world_from_local[0], world_from_local[0]),
        dot(world_from_local[1], world_from_local[1]),
        dot(world_from_local[2], world_from_local[2]),
    ));
    var ellipsoid_inverse_scale_and_rotation = mat4x4_to_mat3x3(world_from_local);
    ellipsoid_inverse_scale_and_rotation[0] *= ellipsoid_inverse_scale.x * ellipsoid_inverse_scale.x;
    ellipsoid_inverse_scale_and_rotation[1] *= ellipsoid_inverse_scale.y * ellipsoid_inverse_scale.y;
    ellipsoid_inverse_scale_and_rotation[2] *= ellipsoid_inverse_scale.z * ellipsoid_inverse_scale.z;

    // View space
    #ifdef VIEW_PROJECTION_ORTHOGRAPHIC
        var ellipse_translation = vec2(0.0);
        let ellipse = project_ellipsoid_orthographic(ellipsoid_inverse_scale_and_rotation, ellipse_translation);
    #else // VIEW_PROJECTION_PERSPECTIVE
        let ellipse = project_ellipsoid_perspective(ellipsoid_inverse_scale_and_rotation, world_from_local[3].xyz);
        let ellipse_translation = extract_translation_of_ellipse(ellipse);
    #endif
    let ellipse_rotation = extract_rotation_of_ellipse(ellipse);
    let ellipse_scale = extract_scale_of_ellipse(ellipse, ellipse_translation, ellipse_rotation);
    #ifdef VIEW_PROJECTION_ORTHOGRAPHIC
        ellipse_translation = (view.view_from_world * world_from_local[3]).xy;
    #endif

    // Clip space
    let discriminant = ellipse[0][0] * ellipse[1][1] - ellipse[0][1] * ellipse[0][1];
    var billboard_vertex = vec4(vertex.position.x, -vertex.position.z, 0.0, 1.0);
    if discriminant > 0.0 {
        var ellipse_transformation = mat2x2(
            vec2(ellipse_rotation.y, -ellipse_rotation.x) * ellipse_scale.x,
            ellipse_rotation * ellipse_scale.y,
        );
        billboard_vertex = view.clip_from_view * vec4(ellipse_transformation * billboard_vertex.xy + ellipse_translation, 0.0, 1.0);
    }

    var vertex_output: VertexOutput;
    vertex_output.instance_index = vertex.instance_index;
    ellipsoid_inverse_scale_and_rotation = transpose(ellipsoid_inverse_scale_and_rotation);
    vertex_output.ellipsoid_inverse_scale_and_rotation_x = ellipsoid_inverse_scale_and_rotation[0].xyz;
    vertex_output.ellipsoid_inverse_scale_and_rotation_y = ellipsoid_inverse_scale_and_rotation[1].xyz;
    vertex_output.ellipsoid_inverse_scale_and_rotation_z = ellipsoid_inverse_scale_and_rotation[2].xyz;
    vertex_output.position = vec4(billboard_vertex.xy, 0.0, 1.0);
    vertex_output.clip_position = vec4(billboard_vertex.xy, 0.0, 1.0);
    #ifdef VIEW_PROJECTION_ORTHOGRAPHIC
        vertex_output.clip_position.z = view.clip_from_view[3][2];
    #endif
    // vertex_output.ellipse_x = ellipse[0];
    // vertex_output.ellipse_y = ellipse[1];
    // vertex_output.ellipse_z = ellipse[2];
    return vertex_output;
}

fn fragment_ray_tracing(vertex_output: VertexOutput, local_position: ptr<function, vec3<f32>>, world_position: ptr<function, vec3<f32>>, world_normal: ptr<function, vec3<f32>>) -> f32 {
    // Ray tracing setup
    let ellipsoid_inverse_scale_and_rotation = mat3x3(
        vertex_output.ellipsoid_inverse_scale_and_rotation_x,
        vertex_output.ellipsoid_inverse_scale_and_rotation_y,
        vertex_output.ellipsoid_inverse_scale_and_rotation_z,
    );
    #ifdef VIEW_PROJECTION_ORTHOGRAPHIC
        let ray_origin = (view.world_from_clip * vertex_output.clip_position).xyz;
        let ray_direction = -view.world_from_view[2].xyz;
        let near_clipping = -view.clip_from_view[3][2] * view.clip_from_view[2][2];
    #else // VIEW_PROJECTION_PERSPECTIVE
        let ray_origin = view.world_from_view[3].xyz;
        let ray_direction = (view.world_from_clip * vertex_output.clip_position).xyz;
        let near_clipping = -view.clip_from_view[3][2];
    #endif
    let world_from_local = get_world_from_local(vertex_output.instance_index);
    /*let M = mat3x3<f32>(vertex_output.ellipse_x, vertex_output.ellipse_y, vertex_output.ellipse_z);
    var view_plane_position = view.view_from_clip * clip_position;
    #ifdef VIEW_PROJECTION_ORTHOGRAPHIC
        view_plane_position.z = 1.0;
    #endif
    fragment_output.color = vec4(vec3(dot(view_plane_position.xyz, M * view_plane_position.xyz)), 1.0);
    return fragment_output;*/

    /*ray_direction = ellipsoid_inverse_scale_and_rotation * ray_direction;
    ray_origin = ellipsoid_inverse_scale_and_rotation * (ray_origin - world_from_local[3].xyz);
    let correct = pow(dot(ray_direction, ray_origin), 2.0) - dot(ray_direction, ray_direction) * (dot(ray_origin, ray_origin) - 1.0);
    let incorrect = dot(view_plane_position.xyz, M * view_plane_position.xyz);
    fragment_output.color = vec4(vec3(incorrect * 0.01), 1.0);
    return fragment_output;*/

    // Ray tracing the ellipsoid
    {
        let o = ellipsoid_inverse_scale_and_rotation * (ray_origin - world_from_local[3].xyz);
        var r = ellipsoid_inverse_scale_and_rotation * ray_direction;
        let a = dot(r, r);
        let b = -dot(r, o);
        let c = dot(o, o) - 1.0;
        var d = (b * b) - a * c;
        if d < 0.0 {
            discard;
        }
        d = sqrt(d);
        r = r / a;
        *local_position = o + r * (b - d);
    }

    *world_position = mat4x4_to_mat3x3(world_from_local) * *local_position + world_from_local[3].xyz;
    let frag_depth = dot(*world_position - view.world_from_view[3].xyz, view.world_from_view[2].xyz);
    #ifdef PREPASS_PIPELINE
        #ifndef VIEW_PROJECTION_ORTHOGRAPHIC
            if frag_depth > near_clipping {
                discard;
            }
        #endif
    #else
        if frag_depth > near_clipping {
            discard;
        }
    #endif
    *world_normal = normalize(transpose(ellipsoid_inverse_scale_and_rotation) * *local_position);
    return bevy_render::view::view_z_to_depth_ndc(frag_depth, view.clip_from_view);
}

fn fragment_illumination(pbr_input: ptr<function, PbrInput>, fragment_output: ptr<function, FragmentOutput>) {
    (*pbr_input).is_orthographic = view.clip_from_view[3].w == 1.0;
    (*pbr_input).V = calculate_view((*pbr_input).world_position, (*pbr_input).is_orthographic);
    #ifdef LOAD_PREPASS_NORMALS
        (*pbr_input).N = bevy_pbr::prepass_utils::prepass_normal(in.position, 0u);
    #else
        (*pbr_input).N = normalize((*pbr_input).world_normal);
    #endif
    #ifdef PREPASS_PIPELINE
        #ifdef DEFERRED_PREPASS
            out.deferred = deferred_gbuffer_from_pbr_input((*pbr_input));
            (*fragment_output).deferred_lighting_pass_id = (*pbr_input).material.deferred_lighting_pass_id;
        #endif
        #ifdef NORMAL_PREPASS
            (*fragment_output).normal = vec4(in.world_normal * 0.5 + vec3(0.5), 1.0);
        #endif
        // #ifdef MOTION_VECTOR_PREPASS
        //     (*fragment_output).motion_vector = calculate_motion_vector((*pbr_input).world_position, in.previous_world_position);
        // #endif
    #else
        (*pbr_input).material.base_color = (*fragment_output).color;
        (*fragment_output).color = apply_pbr_lighting((*pbr_input));
        (*fragment_output).color = main_pass_post_lighting_processing((*pbr_input), (*fragment_output).color);
    #endif
}

@fragment
fn fragment(vertex_output: VertexOutput) -> FragmentOutput {
    var local_position: vec3<f32>;
    var world_position: vec3<f32>;
    var world_normal: vec3<f32>;
    var fragment_output: FragmentOutput;
    fragment_output.frag_depth = fragment_ray_tracing(vertex_output, &local_position, &world_position, &world_normal);
    #ifndef PREPASS_PIPELINE
        fragment_output.color = vec4(local_position * 0.5 + vec3(0.5), 1.0);
    #endif

    // Illumination
    var pbr_input: PbrInput = pbr_input_new();
    pbr_input.flags = mesh[vertex_output.instance_index].flags;
    pbr_input.frag_coord = vertex_output.position;
    pbr_input.world_position = vec4(world_position, 1.0);
    pbr_input.world_normal = world_normal;
    #ifndef PREPASS_PIPELINE
        pbr_input.material.metallic = 0.6;
        pbr_input.material.perceptual_roughness = 0.7;
    #endif
    fragment_illumination(&pbr_input, &fragment_output);
    return fragment_output;
}
