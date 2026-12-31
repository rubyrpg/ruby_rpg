# frozen_string_literal: true

describe Engine::Physics::Components::Rigidbody do
  describe ".create" do
    it "creates a dynamic body with sensible defaults" do
      rigidbody = described_class.create

      expect(rigidbody.body_type).to eq(:dynamic)
      expect(rigidbody.linear_velocity).to eq(CGLM::Vec3[0, 0, 0])
      expect(rigidbody.angular_velocity).to eq(CGLM::Vec3[0, 0, 0])
      expect(rigidbody.linear_damping).to eq(0.0)
      expect(rigidbody.angular_damping).to eq(0.0)
      expect(rigidbody.gravity_scale).to eq(1.0)
      expect(rigidbody.enable_sleep).to eq(true)
      expect(rigidbody.awake?).to eq(true)
      expect(rigidbody.bullet?).to eq(false)
    end

    it "accepts custom properties" do
      rigidbody = described_class.create(
        body_type: :kinematic,
        linear_velocity: CGLM::Vec3[1, 2, 3],
        angular_velocity: CGLM::Vec3[4, 5, 6],
        linear_damping: 0.1,
        angular_damping: 0.2,
        gravity_scale: 0.5,
        enable_sleep: false,
        awake: false,
        bullet: true
      )

      expect(rigidbody.body_type).to eq(:kinematic)
      expect(rigidbody.linear_velocity).to eq(CGLM::Vec3[1, 2, 3])
      expect(rigidbody.angular_velocity).to eq(CGLM::Vec3[4, 5, 6])
      expect(rigidbody.linear_damping).to be_within(1e-6).of(0.1)
      expect(rigidbody.angular_damping).to be_within(1e-6).of(0.2)
      expect(rigidbody.gravity_scale).to be_within(1e-6).of(0.5)
      expect(rigidbody.enable_sleep).to eq(false)
      expect(rigidbody.awake?).to eq(false)
      expect(rigidbody.bullet?).to eq(true)
    end

    it "creates static and kinematic bodies with motion locks" do
      static = described_class.create(body_type: :static)
      Engine::GameObject.create(components: [
        static,
        Engine::Physics::Components::CubeCollider.create
      ])
      expect(static.body.type).to eq(:static)

      kinematic = described_class.create(
        body_type: :kinematic,
        motion_locks: { linear: [:x, :z], angular: [:y] }
      )
      Engine::GameObject.create(components: [
        kinematic,
        Engine::Physics::Components::CubeCollider.create
      ])
      expect(kinematic.body.type).to eq(:kinematic)
      expect(kinematic.motion_locks).to eq({ linear: [:x, :z], angular: [:y] })
    end

    it "rejects an invalid body type" do
      expect { described_class.create(body_type: :kinetic) }.to raise_error(ArgumentError)
    end
  end

  describe "attached body" do
    it "creates a Box3D body and exposes Box3D properties" do
      collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5, density: 2.0)
      rigidbody = described_class.create(gravity_scale: 0.0)
      game_object = Engine::GameObject.create(pos: CGLM::Vec3[1, 2, 3], components: [rigidbody, collider])

      expect(rigidbody.body).to be_a(Box3D::Body)
      expect(rigidbody.body_type).to eq(:dynamic)
      expect(rigidbody.mass).to be_within(1e-3).of(4.0 / 3.0 * Math::PI * 0.5**3 * 2.0)
      expect(rigidbody.body.position).to be_vector(CGLM::Vec3[1, 2, 3])
      expect(collider.body).to eq(rigidbody.body)
      expect(rigidbody.body.shapes).to contain_exactly(collider.shape)
      expect(game_object).not_to be_nil
    end

    it "applies property changes made before attachment when the body is created" do
      rigidbody = described_class.create
      rigidbody.linear_velocity = CGLM::Vec3[1, 2, 3]
      rigidbody.motion_locks = { linear: [:x], angular: [:y] }
      rigidbody.bullet = true

      Engine::GameObject.create(components: [rigidbody, Engine::Physics::Components::SphereCollider.create])

      expect(rigidbody.linear_velocity).to be_vector(CGLM::Vec3[1, 2, 3])
      expect(rigidbody.motion_locks).to eq({ linear: [:x], angular: [:y] })
      expect(rigidbody.body.bullet?).to eq(true)
    end

    it "raises when its body has been destroyed instead of silently ignoring changes" do
      rigidbody = described_class.create
      game_object = Engine::GameObject.create(components: [rigidbody, Engine::Physics::Components::SphereCollider.create])
      game_object.destroy!

      expect { rigidbody.body }.to raise_error(RuntimeError, /no longer attached/)
      expect { rigidbody.motion_locks = { linear: [:x], angular: [] } }.to raise_error(RuntimeError, /no longer attached/)
      expect { rigidbody.mass }.to raise_error(RuntimeError, /no longer attached/)
    end

    it "proxies property mutations to Box3D" do
      rigidbody = described_class.create
      Engine::GameObject.create(components: [
        rigidbody,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5, density: 1.0)
      ])

      rigidbody.body_type = :kinematic
      rigidbody.linear_velocity = CGLM::Vec3[1, 2, 3]
      rigidbody.angular_velocity = CGLM::Vec3[0, 1, 0]
      rigidbody.linear_damping = 0.25
      rigidbody.angular_damping = 0.5
      rigidbody.gravity_scale = 0.0
      rigidbody.enable_sleep = false
      rigidbody.bullet = true

      expect(rigidbody.body.type).to eq(:kinematic)
      expect(rigidbody.body.linear_velocity).to be_vector(CGLM::Vec3[1, 2, 3])
      expect(rigidbody.body.angular_velocity).to be_vector(CGLM::Vec3[0, 1, 0])
      expect(rigidbody.body.linear_damping).to be_within(1e-6).of(0.25)
      expect(rigidbody.body.angular_damping).to be_within(1e-6).of(0.5)
      expect(rigidbody.body.gravity_scale).to be_within(1e-6).of(0.0)
      expect(rigidbody.body.sleep_enabled?).to eq(false)
      expect(rigidbody.body.bullet?).to eq(true)
    end

    it "applies forces and impulses world space" do
      rigidbody = described_class.create(gravity_scale: 0.0)
      Engine::GameObject.create(components: [
        rigidbody,
        Engine::Physics::Components::CubeCollider.create(half_extents: CGLM::Vec3[0.5, 0.5, 0.5], density: 2.0)
      ])

      rigidbody.apply_linear_impulse_to_center(CGLM::Vec3[4, 0, 0])
      expect(rigidbody.linear_velocity).to be_vector(CGLM::Vec3[2, 0, 0])

      rigidbody.linear_velocity = CGLM::Vec3[0, 0, 0]
      rigidbody.apply_linear_impulse(CGLM::Vec3[1, 0, 0], CGLM::Vec3[0, 1, 0])
      expect(rigidbody.linear_velocity).to be_vector(CGLM::Vec3[0.5, 0, 0])
      expect(rigidbody.angular_velocity[2]).to be < -0.5

      rigidbody.apply_angular_impulse(CGLM::Vec3[0, 1, 0])
      expect(rigidbody.angular_velocity[1]).to be > 0.0

      rigidbody.linear_velocity = CGLM::Vec3[0, 0, 0]
      rigidbody.apply_force_to_center(CGLM::Vec3[10, 0, 0])
      Engine::Physics.step(1.0 / 60.0)
      expect(rigidbody.linear_velocity[0]).to be_within(0.01).of(10.0 / 2.0 / 60.0)
    end

    it "applies torque" do
      rigidbody = described_class.create(gravity_scale: 0.0)
      Engine::GameObject.create(components: [
        rigidbody,
        Engine::Physics::Components::CubeCollider.create(half_extents: CGLM::Vec3[0.5, 0.5, 0.5], density: 2.0)
      ])

      rigidbody.apply_torque(CGLM::Vec3[0, 6, 0])
      Engine::Physics.step(1.0 / 60.0)

      expect(rigidbody.angular_velocity[1]).to be_within(1e-3).of(6.0 / (2.0 / 6.0) / 60.0)
    end
  end

  describe "parenting" do
    it "raises when an ancestor already has a Rigidbody" do
      parent = Engine::GameObject.create(components: [described_class.create])
      child = -> { Engine::GameObject.create(parent: parent, components: [described_class.create]) }

      expect(&child).to raise_error(Engine::Physics::NestedRigidbodyError, /ancestor/)
    end

    it "raises for a deeper descendant as well" do
      parent = Engine::GameObject.create(components: [described_class.create])
      middle = Engine::GameObject.create(parent: parent)
      grandchild = -> { Engine::GameObject.create(parent: middle, components: [described_class.create]) }

      expect(&grandchild).to raise_error(Engine::Physics::NestedRigidbodyError)
    end

    it "raises even when the child also has a collider before the rigidbody" do
      parent = Engine::GameObject.create(components: [described_class.create])
      child = lambda do
        Engine::GameObject.create(
          parent: parent,
          components: [
            Engine::Physics::Components::SphereCollider.create,
            described_class.create
          ]
        )
      end

      expect(&child).to raise_error(Engine::Physics::NestedRigidbodyError)
    end

    it "allows sibling rigidbodies under a non-physics parent" do
      parent = Engine::GameObject.create(name: "Root")
      first = Engine::GameObject.create(name: "First", parent: parent, components: [described_class.create])
      second = Engine::GameObject.create(name: "Second", parent: parent, components: [described_class.create])

      expect(first.components.first.body).to be_a(Box3D::Body)
      expect(second.components.first.body).to be_a(Box3D::Body)
    end
  end

  describe "serialization round-trip" do
    it "serializes and deserializes properties and starts a new body" do
      original = described_class.create(
        body_type: :kinematic,
        linear_velocity: CGLM::Vec3[1, 2, 3],
        angular_velocity: CGLM::Vec3[0, 0.5, 0],
        linear_damping: 0.1,
        angular_damping: 0.2,
        gravity_scale: 0.0,
        enable_sleep: false,
        awake: false,
        bullet: true
      )
      Engine::GameObject.create(components: [
        original,
        Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      ])

      serialized = Engine::Serialization::GraphSerializer.serialize(original.game_object)
      restored_objects = Engine::Serialization::GraphSerializer.deserialize(serialized)
      restored_object = restored_objects.find { |object| object.is_a?(Engine::GameObject) }
      restored = restored_object.components.find { |component| component.is_a?(described_class) }

      expect(restored).not_to be_nil
      expect(restored.body_type).to eq(:kinematic)
      expect(restored.linear_velocity).to be_vector(CGLM::Vec3[1, 2, 3])
      expect(restored.angular_velocity).to be_vector(CGLM::Vec3[0, 0.5, 0])
      expect(restored.linear_damping).to be_within(1e-6).of(0.1)
      expect(restored.angular_damping).to be_within(1e-6).of(0.2)
      expect(restored.gravity_scale).to be_within(1e-6).of(0.0)
      expect(restored.enable_sleep).to eq(false)
      expect(restored.bullet?).to eq(true)
      expect(restored.body).to be_a(Box3D::Body)
      expect(restored.body.shapes.length).to eq(1)
    end
  end
end
