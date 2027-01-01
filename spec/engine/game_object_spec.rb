# frozen_string_literal: true

describe Engine::GameObject do
  describe ".create" do
    it 'creates the object' do
      expect(Engine::GameObject.create).to be_a(Engine::GameObject)
    end

    it "sets the position of the object" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20])

      expect(object.x).to eq(10)
      expect(object.y).to eq(20)
    end

    it "sets the rotation of the object" do
      object = Engine::GameObject.create(rotation: 90)

      expect(object.euler_angles).to be_vector(CGLM::Vec3[0, 0, 90])
    end

    it "sets the name of the object" do
      object = Engine::GameObject.create(name: "Test Object")

      expect(object.name).to eq("Test Object")
    end

    it "sets the components of the object" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      expect(object.components).to eq([component])
    end

    it "calls start on all components" do
      component = Engine::Component.create
      expect(component).to receive(:start)
      Engine::GameObject.create(components: [component])
    end

    it "sets the game object on all components" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      expect(component.game_object).to eq(object)
    end

    it "adds the object to the list of objects" do
      object = Engine::GameObject.create

      expect(Engine::GameObject.objects).to include(object)
    end
  end

  describe ".update_all" do
    let(:component) { Engine::Component.create }
    let!(:object) { Engine::GameObject.create(components: [component]) }

    it 'calls update on all components' do
      expect(component).to receive(:update)

      Engine::GameObject.update_all(0.1)
    end
  end

  describe "#x" do
    it "returns the x position of the object" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20])

      expect(object.x).to eq(10)
    end
  end

  describe "#x=" do
    it "sets the x position of the object" do
      object = Engine::GameObject.create

      object.x = 10

      expect(object.x).to eq(10)
    end
  end

  describe "#y" do
    it "returns the y position of the object" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20])

      expect(object.y).to eq(20)
    end
  end

  describe "#z=" do
    it "sets the z position of the object" do
      object = Engine::GameObject.create

      object.z = 20

      expect(object.z).to eq(20)
    end
  end

  describe "#world_pos" do
    it "returns the position when there is no parent" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 30])

      expect(object.world_pos).to eq(CGLM::Vec3[10, 20, 30])
    end

    it "returns the world position when there is a parent" do
      parent = Engine::GameObject.create(pos: CGLM::Vec3[100, 200, 300])
      child = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 30], parent: parent)

      expect(child.world_pos).to eq(CGLM::Vec3[110, 220, 330])
    end
  end

  describe "#world_rotation" do
    it "returns the local rotation when there is no parent" do
      rotation = CGLM::Quat.from_euler(CGLM::Vec3[10, 20, 30], degrees: true)
      object = Engine::GameObject.create(rotation: rotation)

      expect(object.world_rotation.same_rotation?(rotation, 1e-5)).to be(true)
    end

    it "composes the local rotation with the parent's world rotation" do
      parent = Engine::GameObject.create(rotation: CGLM::Vec3[30, 45, 60])
      child = Engine::GameObject.create(rotation: CGLM::Vec3[10, 20, 30], parent: parent)

      expect(
        child.world_rotation.same_rotation?(child.rotation * parent.rotation, 1e-5)
      ).to be(true)
    end

    it "updates when the parent rotates" do
      parent = Engine::GameObject.create
      child = Engine::GameObject.create(rotation: CGLM::Vec3[10, 0, 0], parent: parent)

      initial = child.world_rotation
      parent.rotation = CGLM::Quat.from_euler(CGLM::Vec3[0, 90, 0], degrees: true)

      expect(child.world_rotation.same_rotation?(initial, 1e-5)).to be(false)
      expect(
        child.world_rotation.same_rotation?(child.rotation * parent.rotation, 1e-5)
      ).to be(true)
    end
  end

  describe "#local_to_world_coordinate" do
    it "converts local coordinates to world coordinates when the object is at 0,0" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[0.0, 0.0])

      result = object.local_to_world_coordinate(CGLM::Vec3[10.0, 0.0, 0.0])

      expect(result).to eq(CGLM::Vec3[10, 0, 0])
    end

    it "converts local coordinates to world coordinates" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10.0, 20.0], rotation: 0.0)

      result = object.local_to_world_coordinate(CGLM::Vec3[10.0, 0.0, 0.0])

      expect(result).to eq(CGLM::Vec3[20, 20, 0])
    end

    it "converts local coordinates to world coordinates when rotated" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20], rotation: 90)

      result = object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])

      expect(result).to be_vector(CGLM::Vec3[10, 10, 0])
    end

    context "when the object has a parent" do
      let(:parent) { Engine::GameObject.create }
      let(:object) { Engine::GameObject.create(parent: parent) }

      it "converts local coordinates to world coordinates" do
        parent.pos = CGLM::Vec3[10, 20, 0]
        object.pos = CGLM::Vec3[10, 20, 0]
        expect(object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to eq(CGLM::Vec3[30, 40, 0])

        parent.pos = CGLM::Vec3[20, 30, 0]
        object.pos = CGLM::Vec3[10, 20, 0]

        expect(object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to eq(CGLM::Vec3[40, 50, 0])

        parent.pos = CGLM::Vec3[200, 30, 0]
        object.pos = CGLM::Vec3[20, 30, 0]

        expect(object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to eq(CGLM::Vec3[230, 60, 0])

        parent.pos = CGLM::Vec3[0, 0, 0]
        parent.rotation = CGLM::Quat.from_euler(CGLM::Vec3[0, 90, 0], degrees: true)
        object.pos = CGLM::Vec3[0, 0, 0]

        expect(parent.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to be_vector(CGLM::Vec3[0, 0, 10])
        expect(object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to be_vector(CGLM::Vec3[0, 0, 10])

        parent.pos = CGLM::Vec3[0, 0, 0]
        parent.rotation = CGLM::Quat.from_euler(CGLM::Vec3[0, 90, 0], degrees: true)
        object.pos = CGLM::Vec3[10, 0, 0]

        expect(object.local_to_world_coordinate(CGLM::Vec3[10, 0, 0])).to be_vector(CGLM::Vec3[0, 0, 20])
      end
    end
  end

  describe "#model_matrix" do
    it "returns the model matrix of the object" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20], rotation: 90)

      result = object.model_matrix

      expected_matrix = [
        0, -1, 0, 0,
        1, 0, 0, 0,
        0, 0, 1, 0,
        10, 20, 0, 1
      ]

      expected_matrix.each_with_index do |value, index|
        expect(result.to_a[index]).to be_within(0.0001).of(value)
      end
    end

    context "when the object has a parent" do
      it "returns the model matrix of the object" do
        parent = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 0], rotation: CGLM::Vec3[0, 0, 90])
        object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 0], parent: parent)

        result = object.model_matrix

        expected_matrix = [
          0, -1, 0, 0,
          1, 0, 0, 0,
          0, 0, 1, 0,
          30, 10, 0, 1
        ]

        expected_matrix.each_with_index do |value, index|
          expect(result.to_a[index]).to be_within(0.0001).of(value)
        end
      end

      it "invalidates cached model_matrix when parent moves via pos=" do
        parent = Engine::GameObject.create(pos: CGLM::Vec3[0, 0, 0])
        child = Engine::GameObject.create(pos: CGLM::Vec3[10, 0, 0], parent: parent)

        # Cache the child's model matrix
        initial_matrix = child.model_matrix
        expect(initial_matrix[0, 3]).to be_within(0.0001).of(10) # x position

        # Move the parent
        parent.pos = CGLM::Vec3[100, 0, 0]

        # Child's model matrix should now reflect parent's new position
        updated_matrix = child.model_matrix
        expect(updated_matrix[0, 3]).to be_within(0.0001).of(110) # 10 + 100

        # Verify the matrix object itself changed (cache invalidated)
        expect(updated_matrix).not_to equal(initial_matrix)
      end

      it "invalidates cached model_matrix when parent moves via x=" do
        parent = Engine::GameObject.create(pos: CGLM::Vec3[0, 0, 0])
        child = Engine::GameObject.create(pos: CGLM::Vec3[10, 0, 0], parent: parent)

        initial_matrix = child.model_matrix
        expect(initial_matrix[0, 3]).to be_within(0.0001).of(10)

        parent.x = 100

        updated_matrix = child.model_matrix
        expect(updated_matrix[0, 3]).to be_within(0.0001).of(110)
        expect(updated_matrix).not_to equal(initial_matrix)
      end

      it "invalidates cached model_matrix when grandparent moves" do
        grandparent = Engine::GameObject.create(pos: CGLM::Vec3[0, 0, 0])
        parent = Engine::GameObject.create(pos: CGLM::Vec3[10, 0, 0], parent: grandparent)
        child = Engine::GameObject.create(pos: CGLM::Vec3[5, 0, 0], parent: parent)

        initial_matrix = child.model_matrix
        expect(initial_matrix[0, 3]).to be_within(0.0001).of(15) # 0 + 10 + 5

        grandparent.x = 100

        updated_matrix = child.model_matrix
        expect(updated_matrix[0, 3]).to be_within(0.0001).of(115) # 100 + 10 + 5
        expect(updated_matrix).not_to equal(initial_matrix)
      end

      it "invalidates cached model_matrix when parent rotates" do
        parent = Engine::GameObject.create(pos: CGLM::Vec3[0, 0, 0])
        child = Engine::GameObject.create(pos: CGLM::Vec3[10, 0, 0], parent: parent)

        initial_matrix = child.model_matrix
        expect(initial_matrix[0, 3]).to be_within(0.0001).of(10) # x = 10
        expect(initial_matrix[1, 3]).to be_within(0.0001).of(0)  # y = 0

        # Rotate parent 90 degrees around z-axis
        parent.rotation = CGLM::Quat.from_euler(CGLM::Vec3[0, 0, 90], degrees: true)

        updated_matrix = child.model_matrix
        # After 90 degree z rotation, child at (10,0) rotates
        expect(updated_matrix[0, 3]).to be_within(0.0001).of(0)
        expect(updated_matrix[1, 3].abs).to be_within(0.0001).of(10)
        expect(updated_matrix).not_to equal(initial_matrix)
      end

      it "invalidates cached model_matrix when parent scales" do
        parent = Engine::GameObject.create(pos: CGLM::Vec3[0, 0, 0])
        child = Engine::GameObject.create(pos: CGLM::Vec3[10, 0, 0], parent: parent)

        initial_matrix = child.model_matrix
        expect(initial_matrix[0, 3]).to be_within(0.0001).of(10)

        parent.scale = CGLM::Vec3[2, 2, 2]

        updated_matrix = child.model_matrix
        expect(updated_matrix[0, 3]).to be_within(0.0001).of(20) # 10 * 2
        expect(updated_matrix).not_to equal(initial_matrix)
      end
    end
  end

  describe "#destroy!" do
    it "removes the object from the list of objects" do
      object = Engine::GameObject.create

      object.destroy!
      Engine::GameObject.erase_destroyed_objects
      expect(Engine::GameObject.objects).not_to include(object)
    end

    it "calls destroy on all components" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      expect(component).to receive(:destroy!)

      object.destroy!
    end
  end

  describe ".destroy_all" do
    it "destroys all objects" do
      object = Engine::GameObject.create(name: "a")
      object2 = Engine::GameObject.create(name: "b")

      Engine::GameObject.destroy_all
      Engine::GameObject.erase_destroyed_objects
      expect(Engine::GameObject.objects).to be_empty
    end
  end

  describe "#right, #up and #forward" do
    it "returns the direction vectors of the object" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 0], rotation: CGLM::Vec3[0, 0, 0])

      expect((object.right - CGLM::Vec3[1, 0, 0]).magnitude).to be_within(0.0001).of(0)
      expect((object.up - CGLM::Vec3[0, 1, 0]).magnitude).to be_within(0.0001).of(0)
      expect((object.forward - CGLM::Vec3[0, 0, 1]).magnitude).to be_within(0.0001).of(0)
    end

    it "returns the direction vectors of the object when rotated" do
      object = Engine::GameObject.create(pos: CGLM::Vec3[10, 20, 0], rotation: CGLM::Vec3[0, 90, 0])

      expect((object.right - CGLM::Vec3[0, 0, 1]).magnitude).to be_within(0.0001).of(0)
      expect((object.up - CGLM::Vec3[0, 1, 0]).magnitude).to be_within(0.0001).of(0)
      expect((object.forward - CGLM::Vec3[-1, 0, 0]).magnitude).to be_within(0.0001).of(0)

      object.rotation = CGLM::Quat.from_euler(CGLM::Vec3[90, 0, 0], degrees: true)

      expect((object.right - CGLM::Vec3[1, 0, 0]).magnitude).to be_within(0.0001).of(0)
      expect((object.up - CGLM::Vec3[0, 0, -1]).magnitude).to be_within(0.0001).of(0)
      expect((object.forward - CGLM::Vec3[0, 1, 0]).magnitude).to be_within(0.0001).of(0)
    end
  end

  describe "parent" do
    it "sets the parent of the object when creating the child" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      expect(object.parent).to eq(parent)
    end

    it "sets the children of the parent when creating the child" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      expect(parent.children).to include(object)
    end

    it "sets the parent of the object" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create

      object.parent = parent

      expect(object.parent).to eq(parent)
    end

    it "sets the children of the parent" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create

      object.parent = parent

      expect(parent.children).to include(object)
    end

    it "removes the object from the parent's children when destroyed" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      object.destroy!
      Engine::GameObject.erase_destroyed_objects

      expect(parent.children).not_to include(object)
    end

    it "destroys the children when the parent is destroyed" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      parent.destroy!
      Engine::GameObject.erase_destroyed_objects

      expect(Engine::GameObject.objects).not_to include(object)
    end

    it "sets the parent of the children to nil when the parent is removed" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      object.parent = nil

      expect(object.parent).to be_nil
    end

    it "removes the object from the parent's children when the parent is removed" do
      parent = Engine::GameObject.create
      object = Engine::GameObject.create(parent: parent)

      object.parent = nil

      expect(parent.children).not_to include(object)
    end
  end

  describe "#rotate_around" do
    it "rotates the object around the z axis" do
      object = Engine::GameObject.create(rotation: CGLM::Vec3[1, 2, 3])

      object.rotate_around(CGLM::Vec3[0, 0, 1], 90)

      expect(object.rotation).to eq((CGLM::Quat.from_axis_angle(CGLM::Vec3[0, 0, 1], 90 * Math::PI / 180) * CGLM::Quat.from_euler(CGLM::Vec3[1, 2, 3], degrees: true)))
    end

    it "rotates the object around multiple axes" do
      object = Engine::GameObject.create(rotation: CGLM::Vec3[1, 2, 3])

      object.rotate_around(CGLM::Vec3[0, 1, 1], 90)

      expect(object.rotation)
        .to eq((CGLM::Quat.from_axis_angle(CGLM::Vec3[0, 1, 1], 90 * Math::PI / 180) * CGLM::Quat.from_euler(CGLM::Vec3[1, 2, 3], degrees: true)))
    end
  end

  describe "#component" do
    it "returns the first component of the given type" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      expect(object.component(Engine::Component)).to eq(component)
    end

    it "returns nil when no component of the given type exists" do
      object = Engine::GameObject.create

      expect(object.component(Engine::Component)).to be_nil
    end

    it "caches the result" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      result1 = object.component(Engine::Component)
      result2 = object.component(Engine::Component)

      expect(result1).to equal(result2)
    end
  end

  describe "#components_of_type" do
    it "returns all components of the given type" do
      component1 = Engine::Component.create
      component2 = Engine::Component.create
      object = Engine::GameObject.create(components: [component1, component2])

      expect(object.components_of_type(Engine::Component)).to eq([component1, component2])
    end

    it "returns empty array when no components of the given type exist" do
      object = Engine::GameObject.create

      expect(object.components_of_type(Engine::Component)).to eq([])
    end

    it "caches the result" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      result1 = object.components_of_type(Engine::Component)
      result2 = object.components_of_type(Engine::Component)

      expect(result1).to equal(result2)
    end
  end

  describe "#all_components" do
    it "returns components, renderers, and ui_renderers combined" do
      component = Engine::Component.create
      object = Engine::GameObject.create(components: [component])

      expect(object.all_components).to include(component)
    end
  end
end
