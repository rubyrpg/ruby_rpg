# Physics

## Overview

`ruby_rpg` uses [Box3D](https://github.com/erincatto/box3d) via the
`box3d_bindings` gem. The engine owns a single global `Box3D::World` and steps
it automatically in the game loop before component updates.

- Units are Box3D's: metres, kilograms and seconds.
- Default gravity is `CGLM::Vec3[0, -9.81, 0]`.
- Box3D is configured with the `:cglm` vector adapter, so all physics
  vectors are `CGLM::Vec3` and Box3D rotations are converted to/from
  `CGLM::Quat` at the engine boundary.
- GameObjects without any collider or rigidbody do not create physics bodies.

Key files:

- `lib/engine/physics.rb` - world lifecycle, stepping, events and raycasts
- `lib/engine/physics/type_conversion.rb` - engine/Box3D type and rotation convention conversion
- `lib/engine/physics/components/` - `Rigidbody`, `SphereCollider`, `CubeCollider`, `CapsuleCollider`
- `samples/physics/physics.rb` - runnable example

## Configuring the world

```ruby
Engine::Physics.gravity = CGLM::Vec3[0, -9.81, 0]
Engine::Physics.sub_steps = 4                  # Box3D sub-steps per frame (default 4)
Engine::Physics.world                          # underlying Box3D::World, for advanced use
```

The engine calls `Engine::Physics.step(delta_time)` automatically in the main
loop. `Engine.stop_game` and `Engine.close` destroy the world through
`Engine::Physics.reset!`. `reset!` also restores gravity/sub-steps defaults and
clears listeners, which makes it useful in tests.

## Bodies and colliders

A `Rigidbody` component creates a dynamic body by default:

```ruby
Engine::GameObject.create(
  pos: CGLM::Vec3[0, 5, 0],
  components: [
    Engine::Physics::Components::Rigidbody.create(
      body_type: :dynamic,          # :static, :kinematic or :dynamic
      linear_velocity: CGLM::Vec3[0, 0, 0],
      angular_velocity: CGLM::Vec3[0, 0, 0],
      linear_damping: 0.0,
      angular_damping: 0.0,
      gravity_scale: 1.0,
      enable_sleep: true,
      awake: true,
      bullet: false
    ),
    Engine::Physics::Components::SphereCollider.create(
      radius: 0.5,
      density: 1000.0
    )
  ]
)
```

A collider on its own creates a static body. Use `Rigidbody` when the object
needs to simulate forces, gravity or collisions.

### Rigidbody methods

- `body` - the underlying `Box3D::Body` (advanced use)
- `body_type`, `body_type=`
- `linear_velocity`, `linear_velocity=`, `angular_velocity`, `angular_velocity=`
- `linear_damping`, `linear_damping=`, `angular_damping`, `angular_damping=`
- `gravity_scale`, `gravity_scale=`
- `enable_sleep`, `enable_sleep=`, `awake?`, `awake=`, `bullet?`, `bullet=`
- `motion_locks`, `motion_locks=` (for example `{ linear: [:x, :z], angular: [:y] }`)
- `mass`
- `apply_force(force, point = nil, wake: true)`
- `apply_force_to_center(force, wake: true)`
- `apply_torque(torque)`
- `apply_linear_impulse(impulse, point = nil, wake: true)`
- `apply_linear_impulse_to_center(impulse, wake: true)`
- `apply_angular_impulse(impulse)`

### Collider options

All colliders share these options:

| Option | Default | Description |
|--------|---------|-------------|
| `center` | `CGLM::Vec3[0, 0, 0]` | Local offset of the shape on the body |
| `density` | `1000.0` | kg/m³, used to compute body mass |
| `friction` | `0.6` | Coulomb friction |
| `restitution` | `0.0` | Bounce (0-1) |
| `rolling_resistance` | `0.0` | Rolling resistance for spheres/capsules |
| `sensor` | `false` | Detect overlaps without colliding |
| `contact_events` | `true` | Emit contact begin/end/hit events |
| `sensor_events` | `true` | Emit sensor begin/end events |
| `hit_events` | `true` | Emit contact hit events |
| `category_bits` | `2**64 - 1` | Collision category bit mask |
| `mask_bits` | `2**64 - 1` | Categories this shape collides with |
| `group_index` | `0` | Non-zero overrides mask filtering |

Geometry-specific options:

- `SphereCollider.create(radius: 1.0, ...)`
- `CubeCollider.create(half_extents: CGLM::Vec3[0.5, 0.5, 0.5], rotation: Engine::Quaternion.new(1, 0, 0, 0), ...)`
- `CapsuleCollider.create(radius: 0.5, height: 2.0, ...)` - `height` is total height including caps

Collider dimensions are explicit and independent of `GameObject#scale`.

## Parenting and compound colliders

- Colliders on a GameObject and its descendants are attached as shapes on the
  nearest ancestor `Rigidbody`'s body. This creates a compound collider.
- A child collider's offset and rotation are baked relative to the owning body
  using the child's local transform under that body.
- Adding a `Rigidbody` under an ancestor that already has one raises
  `Engine::Physics::NestedRigidbodyError`.
- A collider with no physics ancestor creates its own static body at its world
  transform.

```ruby
car = Engine::GameObject.create(components: [
  Engine::Physics::Components::Rigidbody.create,
  Engine::Physics::Components::CubeCollider.create(half_extents: CGLM::Vec3[1, 0.5, 2])
])

Engine::GameObject.create(
  parent: car,
  pos: CGLM::Vec3[1.5, 0, 0],
  components: [Engine::Physics::Components::SphereCollider.create(radius: 0.5)]
)
```

## Transform synchronisation

- On start, bodies are created from the GameObject's world position and rotation.
- After each step, Box3D's body transform is written back to the GameObject. For
  parented objects (under a non-physics parent), the world transform is converted
  back to local coordinates.
- If a GameObject is moved or rotated directly after starting, the physics layer
  detects the change and teleports the body to the new transform. Dynamic bodies
  are woken when this happens.

## Events and raycasts

See the wiki/events section or subscribe globally:

```ruby
listener = Engine::Physics.subscribe(:contact_begin) { |event| puts "#{event.a} hit #{event.b}" }
Engine::Physics.subscribe_contact_hit { |event| puts event.approach_speed }
Engine::Physics.unsubscribe(:contact_begin, listener)

# Convenience aliases
Engine::Physics.subscribe_contact_begin { |event| ... }
Engine::Physics.unsubscribe_contact_begin(handler) # pass no handler to clear all for that event
```

Subscribe callbacks directly on a collider component:

```ruby
collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)

collider.subscribe_contact_begin { |other| puts "Touched #{other.game_object.name}" }
collider.subscribe_contact_end   { |other| puts "Left #{other.game_object.name}" }
collider.subscribe_contact_hit   { |other, point:, normal:, approach_speed:| puts approach_speed }
collider.subscribe_sensor_begin  { |other| puts "Entered #{other.game_object.name}" }
collider.subscribe_sensor_end    { |other| puts "Exited #{other.game_object.name}" }
```

`other` is the other collider component involved in the event. Each
`subscribe_*` method returns the block; pass it to the matching
`unsubscribe_*` method to remove just that handler, or call `unsubscribe_*`
without arguments to clear all handlers for that event. Callbacks can be
registered before or after the collider starts, and they are removed when the
collider is destroyed. Both colliders in a contact receive their own callbacks.

Callbacks are stored on the collider. If a separate script component registers
a callback and can be destroyed while the collider still exists, unsubscribe it
in that component's `destroy`:

```ruby
def start
  @handle = @collider.subscribe_contact_hit { |other| on_hit(other) }
end

def destroy
  @collider.unsubscribe_contact_hit(@handle) # pass no block to clear all contact_hit callbacks
end
```

Each handler is invoked at most once per event; dispatch stops for a collider
as soon as it is destroyed, and destroying/resetting physics from inside a
callback is handled safely.

Raycasts:

```ruby
hit = Engine::Physics.raycast(
  CGLM::Vec3[0, 5, 0],
  CGLM::Vec3[0, -1, 0],
  max_distance: 20.0,
  mask_bits: nil,
  category_bits: nil
)

if hit
  hit.collider      # collider component that was hit
  hit.point         # CGLM::Vec3
  hit.normal        # CGLM::Vec3
  hit.distance      # distance along the ray
  hit.fraction      # 0.0-1.0 along the translation
end

# Or use Box3D translation semantics:
Engine::Physics.cast_ray(CGLM::Vec3[0, 5, 0], CGLM::Vec3[0, -10, 0])
```

## Serialization

Physics components are serializable. Their configuration is saved and restored
by the scene serialization system; native Box3D bodies and shapes are created
again when the restored scene is awoken/started.

## Current limitations

- Box3D bindings do not expose joints yet, so there is no articulated ragdoll or
  joint-constrained physics.
- Collider geometry/offset changes made after start do not rebuild existing shapes.
- Shapes have no local transform in Box3D v0.1.0; compound collider offsets are
  baked into the shape geometry when attached.
