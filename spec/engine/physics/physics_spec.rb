# frozen_string_literal: true

describe Engine::Physics do
  describe "configuration" do
    it "has Box3D SI defaults" do
      expect(Box3D.config.vector_adapter).to eq(:matrix)
      expect(described_class.gravity).to be_vector(Vector[0, -9.81, 0])
      expect(described_class.sub_steps).to eq(4)
      expect(described_class.world.gravity).to be_a(Vector)
      expect(described_class.world.gravity).to be_vector(Vector[0, -9.81, 0])
    end

    it "configures gravity before and after the world is created" do
      described_class.gravity = Vector[0, -5, 0]
      expect(described_class.world.gravity).to be_vector(Vector[0, -5, 0])

      described_class.gravity = Vector[1, 2, 3]
      expect(described_class.gravity).to be_vector(Vector[1, 2, 3])
      expect(described_class.world.gravity).to be_vector(Vector[1, 2, 3])
    end

    it "validates gravity and sub-steps" do
      expect { described_class.gravity = [1, 2, 3] }.to raise_error(ArgumentError)
      expect { described_class.gravity = [0, -9.81] }.to raise_error(ArgumentError)
      expect { described_class.sub_steps = 0 }.to raise_error(ArgumentError)
      expect { described_class.sub_steps = 2.5 }.to raise_error(ArgumentError)
    end

    it "resets configuration and destroys the world" do
      described_class.gravity = Vector[0, -5, 0]
      described_class.sub_steps = 2
      old_world = described_class.world

      described_class.reset!

      expect(old_world).not_to be_valid
      expect(described_class.gravity).to be_vector(Vector[0, -9.81, 0])
      expect(described_class.sub_steps).to eq(4)
    end
  end

  describe ".step" do
    it "ignores non-positive delta times" do
      expect { described_class.step(0) }.not_to raise_error
      expect { described_class.step(-1) }.not_to raise_error
    end

    it "lets a dynamic sphere fall and settle on a static floor" do
      described_class.gravity = Vector[0, -10, 0]
      floor = Engine::GameObject.create(components: [
        Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      ])
      sphere_rigidbody = Engine::Physics::Components::Rigidbody.create
      sphere = Engine::GameObject.create(pos: Vector[0, 4, 0], components: [
        sphere_rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      ])

      300.times { described_class.step(1.0 / 60.0) }

      expect(floor).not_to be_nil
      expect(sphere.pos[1]).to be_within(0.05).of(1.0)
      expect(sphere_rigidbody.linear_velocity[1].abs).to be < 0.05
    end

    it "writes simulated rotation back to the GameObject" do
      described_class.gravity = Vector[0, 0, 0]
      rigidbody = Engine::Physics::Components::Rigidbody.create(
        angular_velocity: Vector[0, 0, 1],
        gravity_scale: 0.0
      )
      game_object = Engine::GameObject.create(components: [
        rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5, density: 1.0)
      ])

      described_class.step(1.0)

      expect(game_object.euler_angles[2]).to be < -10.0
      expect(rigidbody.angular_velocity).not_to be_vector(Vector[0, 0, 0])
      expect(
        Engine::Physics::TypeConversion.engine_quaternion_to_physics(game_object.world_rotation).same_rotation?(
          Engine::Physics::TypeConversion.quaternion(rigidbody.body.rotation),
          1e-3
        )
      ).to be(true)
    end

    it "synchronises a rigidbody parented to a non-physics object" do
      described_class.gravity = Vector[0, 0, 0]
      parent = Engine::GameObject.create(pos: Vector[10, 0, 0], rotation: Vector[0, 0, 90])
      rigidbody = Engine::Physics::Components::Rigidbody.create(linear_velocity: Vector[0, 1, 0], gravity_scale: 0.0)
      child = Engine::GameObject.create(parent: parent, pos: Vector[1, 0, 0], components: [
        rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5, density: 1.0)
      ])

      described_class.step(1.0)

      expect(child.world_pos).to be_vector(Vector[10, 0, 0], tolerance: 1e-3)
      expect(child.pos).to be_vector(Vector[0, 0, 0], tolerance: 1e-3)
    end

    it "detects external transform changes and teleports the body" do
      described_class.gravity = Vector[0, 0, 0]
      rigidbody = Engine::Physics::Components::Rigidbody.create
      sphere = Engine::GameObject.create(pos: Vector[0, 0, 0], components: [
        rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      ])

      described_class.step(1.0 / 60.0)
      sphere.pos = Vector[5, 0, 0]
      described_class.step(1.0 / 60.0)

      expect(Vector[*rigidbody.body.position]).to be_vector(Vector[5, 0, 0])
      expect(sphere.pos).to be_vector(Vector[5, 0, 0])
    end

    it "wakes a sleeping body when it is moved externally" do
      floor = Engine::GameObject.create(components: [
        Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      ])
      rigidbody = Engine::Physics::Components::Rigidbody.create
      sphere = Engine::GameObject.create(pos: Vector[0, 1, 0], components: [
        rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      ])

      300.times { described_class.step(1.0 / 60.0) }
      expect(sphere).not_to be_nil
      sphere.pos = Vector[0, 4, 0]
      60.times { described_class.step(1.0 / 60.0) }

      expect(sphere.pos[1]).to be < 4.0
      expect(floor).not_to be_nil
    end
  end

  describe "events" do
    it "reports contact begin and hit events globally and to collider callbacks" do
      received = []
      hits = []
      described_class.subscribe_contact_begin { |event| received << event }
      described_class.subscribe_contact_hit { |event| hits << event }

      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      floor = Engine::GameObject.create(components: [floor_collider])
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      sphere_rigidbody = Engine::Physics::Components::Rigidbody.create
      sphere = Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        sphere_rigidbody,
        sphere_collider
      ])

      sphere_callbacks = []
      floor_callbacks = []
      sphere_collider.subscribe_contact_begin { |other| sphere_callbacks << [:begin, other] }
      sphere_collider.subscribe_contact_hit do |other, point:, normal:, approach_speed:|
        sphere_callbacks << [:hit, other, point, normal, approach_speed]
      end
      floor_collider.subscribe_contact_begin { |other| floor_callbacks << other }
      # A simple one-argument block should also work for hit events.
      floor_collider.subscribe_contact_hit { |other| floor_callbacks << other }

      120.times { described_class.step(1.0 / 60.0) }

      expect(floor).not_to be_nil
      expect(sphere).not_to be_nil
      expect(received).not_to be_empty
      event = received.first
      expect([event.a, event.b]).to contain_exactly(floor_collider, sphere_collider)

      expect(hits).not_to be_empty
      hit = hits.first
      expect(hit.point).to be_a(Vector)
      expect(hit.normal).to be_a(Vector)
      expect(hit.approach_speed).to be > 1.0

      begin_callback = sphere_callbacks.find { |callback| callback.first == :begin }
      expect(begin_callback[1]).to eq(floor_collider)

      hit_callback = sphere_callbacks.find { |callback| callback.first == :hit }
      expect(hit_callback).not_to be_nil
      expect(hit_callback[1]).to eq(floor_collider)
      expect(hit_callback[2]).to be_a(Vector)
      expect(hit_callback[3]).to be_a(Vector)
      expect(hit_callback[4]).to be > 1.0
      expect(floor_callbacks).to include(sphere_collider)
    end

    it "reports contact end events when shapes separate" do
      ends = []
      described_class.subscribe_contact_end { |event| ends << event }

      Engine::GameObject.create(components: [
        Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      ])
      rigidbody = Engine::Physics::Components::Rigidbody.create
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      end_callbacks = []
      sphere_collider.subscribe_contact_end { |other| end_callbacks << other }
      sphere = Engine::GameObject.create(pos: Vector[0, 2, 0], components: [
        rigidbody,
        sphere_collider
      ])
      begin_count = 0
      described_class.subscribe_contact_begin { |_event| begin_count += 1 }

      120.times { described_class.step(1.0 / 60.0) }
      expect(begin_count).to be > 0

      sphere.pos = Vector[0, 10, 0]
      rigidbody.awake = true
      5.times { described_class.step(1.0 / 60.0) }

      expect(ends).not_to be_empty
      expect(end_callbacks).not_to be_empty
    end

    it "reports sensor begin and end events without blocking motion" do
      sensor_begins = []
      sensor_ends = []
      described_class.subscribe_sensor_begin { |event| sensor_begins << event }
      described_class.subscribe_sensor_end { |event| sensor_ends << event }

      sensor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[1, 1, 1], sensor: true)
      sensor = Engine::GameObject.create(components: [sensor_collider])
      rigidbody = Engine::Physics::Components::Rigidbody.create(linear_velocity: Vector[4, 0, 0], gravity_scale: 0.0)
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      sensor_callbacks = []
      sensor_collider.subscribe_sensor_begin { |other| sensor_callbacks << [:begin, other] }
      sensor_collider.subscribe_sensor_end { |other| sensor_callbacks << [:end, other] }
      sphere = Engine::GameObject.create(pos: Vector[-3, 0, 0], components: [rigidbody, sphere_collider])

      120.times { described_class.step(1.0 / 60.0) }

      expect(sensor).not_to be_nil
      expect(sensor_begins.length).to eq(1)
      expect(sensor_begins.first.sensor).to eq(sensor_collider)
      expect(sensor_begins.first.visitor).to eq(sphere_collider)
      expect(sensor_ends.length).to eq(1)
      expect(sensor_ends.first.sensor).to eq(sensor_collider)
      expect(sensor_ends.first.visitor).to eq(sphere_collider)
      expect(sensor_callbacks).to eq([[:begin, sphere_collider], [:end, sphere_collider]])
      expect(sphere.pos).to be_vector(Vector[5, 0, 0], tolerance: 0.05)
    end

    it "does not emit events for colliders that disable them" do
      events = []
      described_class.subscribe_contact_begin { |event| events << event }

      floor = Engine::GameObject.create(components: [
        Engine::Physics::Components::CubeCollider.create(
          half_extents: Vector[20, 0.5, 20], contact_events: false, hit_events: false
        )
      ])
      sphere = Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        Engine::Physics::Components::Rigidbody.create,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5, contact_events: false, hit_events: false)
      ])
      120.times { described_class.step(1.0 / 60.0) }

      expect(floor).not_to be_nil
      expect(sphere).not_to be_nil
      expect(events).to be_empty
    end

    it "stops invoking callbacks once a collider is destroyed during dispatch" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      Engine::GameObject.create(components: [floor_collider])
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      sphere = Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        Engine::Physics::Components::Rigidbody.create,
        sphere_collider
      ])

      first_called = false
      second_called = false
      sphere_collider.subscribe_contact_begin do
        first_called = true
        sphere.destroy!
      end
      sphere_collider.subscribe_contact_begin { second_called = true }

      expect { 120.times { described_class.step(1.0 / 60.0) } }.not_to raise_error
      expect(first_called).to be(true)
      expect(second_called).to be(false)
    end

    it "handles resetting physics from inside an event callback" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      Engine::GameObject.create(components: [floor_collider])
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        Engine::Physics::Components::Rigidbody.create,
        sphere_collider
      ])

      resets = 0
      sphere_collider.subscribe_contact_begin do
        resets += 1
        described_class.reset!
      end

      expect { 120.times { described_class.step(1.0 / 60.0) } }.not_to raise_error
      expect(resets).to eq(1)
    end

    it "allows callbacks to be unregistered" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])
      Engine::GameObject.create(components: [floor_collider])
      sphere_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        Engine::Physics::Components::Rigidbody.create,
        sphere_collider
      ])

      called = false
      handler = sphere_collider.subscribe_contact_begin { called = true }
      sphere_collider.unsubscribe_contact_begin(handler)

      120.times { described_class.step(1.0 / 60.0) }

      expect(called).to be(false)
    end

    it "supports unsubscribing listeners" do
      calls = 0
      listener = proc { calls += 1 }
      described_class.subscribe(:contact_begin, &listener)
      described_class.unsubscribe(:contact_begin, listener)

      Engine::GameObject.create(components: [Engine::Physics::Components::CubeCollider.create(half_extents: Vector[20, 0.5, 20])])
      Engine::GameObject.create(pos: Vector[0, 3, 0], components: [
        Engine::Physics::Components::Rigidbody.create,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      ])
      120.times { described_class.step(1.0 / 60.0) }

      expect(calls).to eq(0)
    end
  end

  describe ".raycast" do
    it "hits the closest collider and returns hit details" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[10, 0.5, 10])
      Engine::GameObject.create(components: [floor_collider])

      hit = described_class.raycast(Vector[0, 5, 0], Vector[0, -1, 0], max_distance: 10.0)

      expect(hit).to be_a(Engine::Physics::RaycastHit)
      expect(hit.collider).to eq(floor_collider)
      expect(hit.shape).to eq(floor_collider.shape)
      expect(hit.point).to be_vector(Vector[0, 0.5, 0], tolerance: 1e-3)
      expect(hit.normal).to be_vector(Vector[0, 1, 0], tolerance: 1e-3)
      expect(hit.distance).to be_within(1e-3).of(4.5)
      expect(hit.fraction).to be_within(1e-3).of(0.45)
    end

    it "returns nil when nothing is hit or no physics world exists" do
      expect(described_class.raycast(Vector[0, 5, 0], Vector[0, -1, 0])).to be_nil

      Engine::GameObject.create(components: [
        Engine::Physics::Components::CubeCollider.create(half_extents: Vector[10, 0.5, 10])
      ])
      expect(described_class.cast_ray(Vector[100, 5, 100], Vector[0, -10, 0])).to be_nil
    end

    it "supports collision category and mask filtering" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(
        half_extents: Vector[10, 0.5, 10], category_bits: 0b10, mask_bits: 0b10
      )
      Engine::GameObject.create(components: [floor_collider])

      expect(described_class.raycast(Vector[0, 5, 0], Vector[0, -1, 0], mask_bits: 0b01)).to be_nil
      hit = described_class.raycast(Vector[0, 5, 0], Vector[0, -1, 0], mask_bits: 0b10)
      expect(hit.collider).to eq(floor_collider)
    end

    it "returns Vector hit fields" do
      floor_collider = Engine::Physics::Components::CubeCollider.create(half_extents: Vector[10, 0.5, 10])
      Engine::GameObject.create(components: [floor_collider])

      hit = described_class.cast_ray(Vector[0, 5, 0], Vector[0, -10, 0])

      expect(hit.point).to be_a(Vector)
      expect(hit.normal).to be_a(Vector)
      expect(hit.point).to be_vector(Vector[0, 0.5, 0], tolerance: 1e-3)
      expect(hit.distance).to be_within(1e-3).of(4.5)
    end

    it "validates ray arguments" do
      expect { described_class.raycast(Vector[0, 5, 0], Vector[0, 0, 0]) }.to raise_error(ArgumentError)
      expect { described_class.raycast(Vector[0, 5, 0], Vector[0, -1, 0], max_distance: 0) }.to raise_error(ArgumentError)
      expect { described_class.cast_ray(Vector[0, 5], Vector[0, -10, 0]) }.to raise_error(ArgumentError)
      expect { described_class.cast_ray(Vector[0, 5, 0], Vector[0, 0, 0]) }.to raise_error(ArgumentError)
      expect { described_class.cast_ray([0, 5, 0], [0, -10, 0]) }.to raise_error(ArgumentError)
      expect { described_class.raycast([0, 5, 0], [0, -1, 0]) }.to raise_error(ArgumentError)
    end
  end
end
