# frozen_string_literal: true

describe "Physics colliders" do
  describe Engine::Physics::Components::SphereCollider do
    it "creates a default sphere collider on a static body" do
      collider = described_class.create
      game_object = Engine::GameObject.create(components: [collider])

      expect(collider.shape.type).to eq(:sphere)
      expect(collider.body.type).to eq(:static)
      expect(game_object).not_to be_nil
    end

    it "rejects non-positive radius" do
      expect { described_class.create(radius: 0) }.to raise_error(ArgumentError)
      expect { described_class.create(radius: -1) }.to raise_error(ArgumentError)
    end

    it "applies material, event and filter options to the shape" do
      collider = described_class.create(
        radius: 1.0,
        density: 2.5,
        friction: 0.2,
        restitution: 0.8,
        rolling_resistance: 0.05,
        sensor: true,
        contact_events: false,
        sensor_events: false,
        hit_events: false,
        category_bits: 0b10,
        mask_bits: 0b101,
        group_index: -3
      )
      Engine::GameObject.create(components: [collider])

      shape = collider.shape
      expect(shape.density).to be_within(1e-4).of(2.5)
      expect(shape.friction).to be_within(1e-5).of(0.2)
      expect(shape.restitution).to be_within(1e-5).of(0.8)
      expect(shape.rolling_resistance).to be_within(1e-5).of(0.05)
      expect(shape).to be_sensor
      expect(shape.contact_events?).to eq(false)
      expect(shape.sensor_events?).to eq(false)
      expect(shape.hit_events?).to eq(false)
      expect(shape.filter).to eq({ category_bits: 0b10, mask_bits: 0b101, group_index: -3 })
    end

    it "applies an offset center" do
      collider = described_class.create(radius: 0.5, center: CGLM::Vec3[1, 0, 0], density: 1.0)
      rigidbody = Engine::Physics::Components::Rigidbody.create
      Engine::GameObject.create(components: [rigidbody, collider])

      expect(rigidbody.body.local_center_of_mass).to be_vector(CGLM::Vec3[1, 0, 0])
    end
  end

  describe Engine::Physics::Components::CubeCollider do
    it "creates a default cube collider as a hull with mass from its density" do
      collider = described_class.create(half_extents: CGLM::Vec3[1, 2, 3], density: 1.0)
      rigidbody = Engine::Physics::Components::Rigidbody.create
      Engine::GameObject.create(components: [rigidbody, collider])

      expect(collider.shape.type).to eq(:hull)
      expect(rigidbody.mass).to be_within(1e-3).of(48.0)
    end

    it "creates an offset and rotated box shape" do
      rotation = CGLM::Quat.from_euler(CGLM::Vec3[0, 90, 0], degrees: true)
      collider = described_class.create(
        half_extents: CGLM::Vec3[0.5, 0.5, 0.5],
        center: CGLM::Vec3[3, 0, 0],
        rotation: rotation,
        density: 1.0
      )
      rigidbody = Engine::Physics::Components::Rigidbody.create
      Engine::GameObject.create(components: [rigidbody, collider])

      expect(rigidbody.mass).to be_within(1e-3).of(1.0)
      expect(rigidbody.body.local_center_of_mass).to be_vector(CGLM::Vec3[3, 0, 0])
    end

    it "rejects invalid half extents" do
      expect { described_class.create(half_extents: CGLM::Vec3[1, 0, 1]) }.to raise_error(ArgumentError)
      expect { described_class.create(half_extents: CGLM::Vec3[1, 1]) }.to raise_error(ArgumentError)
    end
  end

  describe Engine::Physics::Components::CapsuleCollider do
    it "creates a capsule with mass from radius, height and density" do
      collider = described_class.create(radius: 0.25, height: 1.5, density: 1.0)
      rigidbody = Engine::Physics::Components::Rigidbody.create
      Engine::GameObject.create(components: [rigidbody, collider])

      cylinder_height = 1.5 - 0.5
      volume = Math::PI * 0.25**2 * cylinder_height + 4.0 / 3.0 * Math::PI * 0.25**3
      expect(collider.shape.type).to eq(:capsule)
      expect(rigidbody.mass).to be_within(1e-4).of(volume)
    end

    it "rejects invalid dimensions" do
      expect { described_class.create(radius: 0) }.to raise_error(ArgumentError)
      expect { described_class.create(radius: 1.0, height: 1.0) }.to raise_error(ArgumentError)
    end
  end

  describe "compound colliders" do
    it "attaches descendant colliders to the nearest rigidbody as shapes" do
      root_collider = Engine::Physics::Components::CubeCollider.create(half_extents: CGLM::Vec3[0.5, 0.5, 0.5], density: 1.0)
      rigidbody = Engine::Physics::Components::Rigidbody.create(gravity_scale: 0.0)
      root = Engine::GameObject.create(
        name: "Compound",
        components: [rigidbody, root_collider]
      )
      child_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5, density: 1.0)
      child = Engine::GameObject.create(
        name: "ChildCollider",
        parent: root,
        pos: CGLM::Vec3[1, 0, 0],
        components: [child_collider]
      )

      shapes = rigidbody.body.shapes
      expect(shapes).to contain_exactly(root_collider.shape, child_collider.shape)
      expect(child_collider.body).to eq(rigidbody.body)
      expect(root_collider.body).to eq(rigidbody.body)
      expect(rigidbody.mass).to be_within(1e-3).of(1.0 + 4.0 / 3.0 * Math::PI * 0.5**3)

      hit = Engine::Physics.raycast(CGLM::Vec3[2, 0, 0], CGLM::Vec3[-1, 0, 0], max_distance: 5.0)
      expect(hit.collider).to eq(child_collider)
      expect(hit.point).to be_vector(CGLM::Vec3[1.5, 0, 0])
      expect(child).not_to be_nil
    end

    it "keeps child collider offsets in the body's local space when the body is rotated" do
      rigidbody = Engine::Physics::Components::Rigidbody.create(gravity_scale: 0.0)
      root = Engine::GameObject.create(rotation: CGLM::Vec3[0, 0, 90], components: [
        rigidbody,
        Engine::Physics::Components::CubeCollider.create(half_extents: CGLM::Vec3[0.25, 0.25, 0.25])
      ])
      child_collider = Engine::Physics::Components::SphereCollider.create(radius: 0.5)
      Engine::GameObject.create(parent: root, pos: CGLM::Vec3[1, 0, 0], components: [child_collider])

      # Engine's Z rotation maps local +X to world -Y.
      hit = Engine::Physics.raycast(CGLM::Vec3[0, -2, 0], CGLM::Vec3[0, 1, 0], max_distance: 5.0)
      expect(hit.collider).to eq(child_collider)
      expect(hit.point).to be_vector(CGLM::Vec3[0, -1.5, 0], tolerance: 1e-3)
    end

    it "removes a child's shape when its collider is destroyed" do
      rigidbody = Engine::Physics::Components::Rigidbody.create(gravity_scale: 0.0)
      root_collider = Engine::Physics::Components::CubeCollider.create
      root = Engine::GameObject.create(components: [rigidbody, root_collider])
      child_collider = Engine::Physics::Components::SphereCollider.create
      child = Engine::GameObject.create(parent: root, components: [child_collider])

      expect(rigidbody.body.shapes.length).to eq(2)
      child.destroy!
      Engine::GameObject.update_all(0.0)

      expect(rigidbody.body.shapes).to contain_exactly(root_collider.shape)
      expect(child_collider.shape).to be_nil
    end

    it "creates a separate static body for a collider under a non-physics parent" do
      parent = Engine::GameObject.create(pos: CGLM::Vec3[0, 5, 0])
      collider = Engine::Physics::Components::SphereCollider.create(radius: 1.0)
      Engine::GameObject.create(parent: parent, pos: CGLM::Vec3[2, 0, 0], components: [collider])

      expect(collider.body.type).to eq(:static)
      expect(collider.body.position).to be_vector(CGLM::Vec3[2, 5, 0])
    end
  end

  describe "serialization round-trip" do
    it "round-trips all collider types and their settings" do
      colliders = [
        Engine::Physics::Components::SphereCollider.create(
          radius: 2.0, center: CGLM::Vec3[1, 2, 3], density: 3.0, friction: 0.1, restitution: 0.9,
          sensor: true, contact_events: false, category_bits: 0b10, mask_bits: 0b11, group_index: 2
        ),
        Engine::Physics::Components::CubeCollider.create(
          half_extents: CGLM::Vec3[1, 2, 3], center: CGLM::Vec3[-1, 0, 1],
          rotation: CGLM::Quat.from_euler(CGLM::Vec3[0, 90, 0], degrees: true), density: 2.0
        ),
        Engine::Physics::Components::CapsuleCollider.create(radius: 0.75, height: 3.0, density: 1.5)
      ]

      colliders.each do |original|
        serialized = Engine::Serialization::ObjectSerializer.serialize(original)
        restored = Engine::Serialization::ObjectSerializer.deserialize(serialized)
        restored.awake
        expect(restored).to be_a(original.class)
        expect(restored.instance_variable_get(:@density)).to eq(original.instance_variable_get(:@density))
        expect(restored.instance_variable_get(:@friction)).to eq(original.instance_variable_get(:@friction))
        expect(restored.instance_variable_get(:@center)).to be_vector(original.instance_variable_get(:@center))

        game_object = Engine::GameObject.create(components: [restored])
        expect(restored.shape).not_to be_nil
        expect(restored.body.type).to eq(:static)
        expect(game_object).not_to be_nil
      end
    end

    it "round-trips a full scene graph including attached physics bodies" do
      rigidbody = Engine::Physics::Components::Rigidbody.create(gravity_scale: 0.0, linear_velocity: CGLM::Vec3[1, 0, 0])
      collider = Engine::Physics::Components::SphereCollider.create(radius: 0.75, restitution: 0.5)
      original = Engine::GameObject.create(name: "PhysicsBody", pos: CGLM::Vec3[4, 5, 6], components: [rigidbody, collider])

      serialized = Engine::Serialization::GraphSerializer.serialize(original)
      restored_objects = Engine::Serialization::GraphSerializer.deserialize(serialized)
      restored = restored_objects.find { |object| object.is_a?(Engine::GameObject) && object.name == "PhysicsBody" }
      restored_collider = restored.components.find { |component| component.is_a?(Engine::Physics::Components::SphereCollider) }
      restored_rigidbody = restored.components.find { |component| component.is_a?(Engine::Physics::Components::Rigidbody) }

      expect(restored.pos).to be_vector(CGLM::Vec3[4, 5, 6])
      expect(restored_rigidbody.body).to be_a(Box3D::Body)
      expect(restored_collider.shape).not_to be_nil
      expect(restored_rigidbody.body.shapes).to contain_exactly(restored_collider.shape)
    end
  end
end
