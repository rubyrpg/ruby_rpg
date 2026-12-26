# frozen_string_literal: true

require_relative "../../lib/ruby_rpg"

# Demonstrates the Box3D-backed physics engine:
# - static floor collider
# - dynamic rigidbodies with sphere and cube colliders
# - a 20-piece heap to exercise contacts, stacking and sleeping
# - compound colliders: child colliders attached to a parent Rigidbody
Engine.start(debug_key: Engine::Input::KEY_BACKSPACE, fullscreen_key: Engine::Input::KEY_F) do
  Engine::Physics.gravity = Vector[0, -9.81, 0]

  Rendering::RenderPipeline.set_skybox_colors(
    ground: Vector[0.12, 0.13, 0.16],
    horizon: Vector[0.45, 0.55, 0.7],
    sky: Vector[0.08, 0.12, 0.25]
  )

  Engine::GameObject.create(
    name: "Camera",
    pos: Vector[0, 7, 14],
    rotation: Vector[14, 0, 0],
    components: [
      Engine::Components::PerspectiveCamera.create(
        fov: 45.0,
        aspect: 1920.0 / 1080.0,
        near: 0.1,
        far: 500.0
      )
    ]
  )

  Engine::GameObject.create(
    name: "Directional Light",
    rotation: Vector[-55, 35, 0],
    components: [
      Engine::Components::DirectionLight.create(
        colour: Vector[1.0, 0.96, 0.9],
        cast_shadows: true,
        shadow_distance: 30.0
      )
    ]
  )

  # Static floor: visual cube scale 20 x 1 x 20 matches half extents 10 x 0.5 x 10.
  Engine::StandardObjects::Cube.create(
    pos: Vector[0, -0.5, 0],
    scale: Vector[20, 1, 20],
    components: [
      Engine::Physics::Components::CubeCollider.create(
        half_extents: Vector[10, 0.5, 10],
        friction: 0.8
      )
    ]
  )

  # Dynamic sphere.
  Engine::StandardObjects::Sphere.create(
    pos: Vector[-2.5, 8, 0],
    scale: Vector[1, 1, 1],
    components: [
      Engine::Physics::Components::Rigidbody.create,
      Engine::Physics::Components::SphereCollider.create(
        radius: 0.5,
        density: 1.0,
        friction: 0.4,
        restitution: 0.75
      )
    ]
  )

  # Dynamic cube dropped at an angle.
  Engine::StandardObjects::Cube.create(
    pos: Vector[0, 11, 0],
    rotation: Vector[25, 35, 15],
    scale: Vector[1, 1, 1],
    components: [
      Engine::Physics::Components::Rigidbody.create,
      Engine::Physics::Components::CubeCollider.create(
        half_extents: Vector[0.5, 0.5, 0.5],
        density: 1.0,
        friction: 0.5,
        restitution: 0.25
      )
    ]
  )

  # Heap of 20 mixed dynamic bodies dropped onto the floor to exercise
  # contacts, stacking, rotation and sleeping.
  20.times do |index|
    layer = index / 4
    slot = index % 4
    x = ((slot % 2) * 2 - 1) * 0.65
    z = ((slot / 2) * 2 - 1) * 0.65
    y = 3.0 + layer * 1.15
    position = Vector[x, y, z]

    if index.even?
      Engine::StandardObjects::Sphere.create(
        pos: position,
        scale: Vector[0.6, 0.6, 0.6],
        components: [
          Engine::Physics::Components::Rigidbody.create,
          Engine::Physics::Components::SphereCollider.create(
            radius: 0.3,
            density: 1.0,
            friction: 0.5,
            restitution: 0.35
          )
        ]
      )
    else
      Engine::StandardObjects::Cube.create(
        pos: position,
        rotation: Vector[(index * 17) % 360, (index * 29) % 360, (index * 43) % 360],
        scale: Vector[0.6, 0.6, 0.6],
        components: [
          Engine::Physics::Components::Rigidbody.create,
          Engine::Physics::Components::CubeCollider.create(
            half_extents: Vector[0.3, 0.3, 0.3],
            density: 1.0,
            friction: 0.5,
            restitution: 0.25
          )
        ]
      )
    end
  end

  # Compound collider: one Rigidbody on the parent, child colliders are shapes
  # on the same Box3D body at their local offsets.
  dumbbell = Engine::GameObject.create(
    name: "Dumbbell",
    pos: Vector[2.5, 9, 0],
    components: [Engine::Physics::Components::Rigidbody.create]
  )

  Engine::StandardObjects::Cube.create(
    parent: dumbbell,
    scale: Vector[1.5, 0.35, 0.35],
    components: [
      Engine::Physics::Components::CubeCollider.create(
        half_extents: Vector[0.75, 0.175, 0.175],
        density: 1.0
      )
    ]
  )

  [-1.25, 1.25].each do |offset_x|
    Engine::StandardObjects::Sphere.create(
      parent: dumbbell,
      pos: Vector[offset_x, 0, 0],
      scale: Vector[1, 1, 1],
      components: [
        Engine::Physics::Components::SphereCollider.create(
          radius: 0.5,
          density: 1.0,
          friction: 0.5,
          restitution: 0.4
        )
      ]
    )
  end
end
