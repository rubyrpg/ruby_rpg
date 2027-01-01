module Engine
  class GameObject
    include Serializable

    serialize :name, :pos, :rotation, :scale, :components, :renderers, :ui_renderers, :parent

    def self.method_added(name)
      @methods ||= Set.new
      return if name == :initialize || name == :destroyed?
      @methods.add(name)
    end

    attr_accessor :name, :components, :renderers, :ui_renderers, :created_at
    attr_reader :pos, :scale, :parent, :local_version, :rotation

    def awake
      # Set defaults
      @name ||= "Game Object"
      @pos ||= CGLM::Vec3[0, 0, 0]
      @rotation ||= CGLM::Vec3[0, 0, 0]
      @scale ||= CGLM::Vec3[1, 1, 1]
      @local_version ||= 0
      @cached_world_version ||= nil
      @created_at ||= Time.now

      # Normalize rotation (handle Numeric/CGLM::Quat/CGLM::Vec3)
      @rotation = normalize_rotation(@rotation)
      @rotation_quaternion = CGLM::Quat.from_euler(@rotation, degrees: true)

      # Normalize pos to ensure 3 components
      @pos = CGLM::Vec3[@pos[0], @pos[1], @pos[2] || 0]

      # Split components by type (handles both .create with mixed array and deserialization with separate arrays)
      all_components = (@components || []) + (@renderers || []) + (@ui_renderers || [])
      @components = all_components.select { |c| !c.renderer? && !c.ui_renderer? }
      @renderers = all_components.select { |c| c.renderer? }
      @ui_renderers = all_components.select { |c| c.ui_renderer? }

      GameObject.object_spawned(self)
      @parent&.add_child(self)

      all_components.each { |component| component.set_game_object(self) }
      all_components.each(&:start)
      GameObject.register_renderers(self)
    end

    private

    def normalize_rotation(rotation)
      if rotation.is_a?(Numeric)
        CGLM::Vec3[0, 0, rotation]
      elsif rotation.is_a?(CGLM::Quat)
        rotation.to_euler * 180.0 / Math::PI
      else
        rotation
      end
    end

    public

    def to_s
      @name
    end

    def children
      @children ||= Set.new
    end

    def component(klass)
      components_of_type(klass).first
    end

    def components_of_type(klass)
      @components_cache ||= {}
      @components_cache[klass] ||= all_components.select { |c| c.is_a?(klass) }
    end

    def all_components
      @all_components ||= @components + @renderers + @ui_renderers
    end

    def add_child(child)
      child.parent = self
      children << child
    end

    def parent=(parent)
      @parent.children.delete(self) if @parent
      @parent = parent
      @local_version += 1
      parent.children << self if parent
    end

    def pos=(value)
      @pos = value
      @local_version += 1
    end

    def scale=(value)
      @scale = value
      @local_version += 1
    end

    def rotation
      @rotation_quaternion
    end

    def rotation=(value)
      raise "Rotation must be a CGLM::Quat" unless value.is_a?(CGLM::Quat)

      @rotation_quaternion = value
      @rotation = value.to_euler * 180.0 / Math::PI
      @local_version += 1
    end

    def euler_angles
      rotation.to_euler * 180.0 / Math::PI
    end

    def x
      @pos[0]
    end

    def x=(value)
      @pos = CGLM::Vec3[value, y, z]
      @local_version += 1
    end

    def y
      @pos[1]
    end

    def y=(value)
      @pos = CGLM::Vec3[x, value, z]
      @local_version += 1
    end

    def z
      @pos[2]
    end

    def z=(value)
      @pos = CGLM::Vec3[x, y, value]
      @local_version += 1
    end

    def world_pos
      m = model_matrix
      @cached_world_pos ||= CGLM::Vec3[m[0, 3], m[1, 3], m[2, 3]]
    end

    def world_rotation
      model_matrix
      @cached_world_rotation ||= parent ? rotation * parent.world_rotation : rotation
    end

    def local_to_world_coordinate(local)
      model_matrix.transform_point(local)
    end

    def world_to_local_coordinate(world)
      model_matrix.inverse.transform_point(world)
    end

    def local_to_world_direction(local)
      model_matrix.transform_direction(local)
    end

    def rotate_around(axis, angle)
      rotation_quaternion = CGLM::Quat.from_axis_angle(axis, angle * Math::PI / 180)

      self.rotation = rotation_quaternion * rotation
    end

    def world_transform_version
      @local_version + (@parent&.world_transform_version || 0)
    end

    def model_matrix
      current_version = world_transform_version
      return @cached_world_matrix if @cached_world_version == current_version

      # Invalidate derived caches
      @cached_world_pos = nil
      @cached_world_rotation = nil
      @cached_right = nil
      @cached_up = nil
      @cached_forward = nil

      @cached_world_version = current_version
      @cached_world_matrix = compute_world_matrix
    end

    private def compute_local_matrix
      rot = euler_angles * Math::PI / 180

      cos_x = Math.cos(rot[0])
      cos_y = Math.cos(rot[1])
      cos_z = Math.cos(rot[2])

      sin_x = Math.sin(rot[0])
      sin_y = Math.sin(rot[1])
      sin_z = Math.sin(rot[2])

      CGLM::Mat4.new([
        scale[0] * (cos_y * cos_z), scale[0] * (-cos_y * sin_z), scale[0] * sin_y, 0.0,
        scale[1] * (cos_x * sin_z + sin_x * sin_y * cos_z), scale[1] * (cos_x * cos_z - sin_x * sin_y * sin_z), scale[1] * -sin_x * cos_y, 0.0,
        scale[2] * (sin_x * sin_z - cos_x * sin_y * cos_z), scale[2] * (sin_x * cos_z + cos_x * sin_y * sin_z), scale[2] * cos_x * cos_y, 0.0,
        x, y, z, 1.0
      ])
    end

    private def compute_world_matrix
      local = compute_local_matrix
      if parent
        parent.model_matrix * local
      else
        local
      end
    end

    def destroyed?
      @destroyed
    end

    def destroy!
      return unless GameObject.objects.include?(self)
      children.each(&:destroy!)
      components.each(&:destroy!)
      ui_renderers.each(&:destroy!)
      renderers.each(&:destroy!)

      GameObject.unregister_renderers(self)
      GameObject.destroyed_objects << self unless @destroyed
      @destroyed = true
    end

    def _erase!
      GameObject.objects.delete(self)
      parent.children.delete(self) if parent
      name = @name
      self.class.instance_variable_get(:@methods).each do |method|
        singleton_class.send(:undef_method, method)
        singleton_class.send(:define_method, method) { raise "This object has been destroyed: #{name}" }
      end
    end

    def self.erase_destroyed_objects
      destroyed_objects.each do |object|
        object._erase!
      end
      @destroyed_objects = []
    end

    def up
      model_matrix
      @cached_up ||= local_to_world_direction(CGLM::Vec3[0, 1, 0])
    end

    def right
      model_matrix
      @cached_right ||= local_to_world_direction(CGLM::Vec3[1, 0, 0])
    end

    def forward
      model_matrix
      @cached_forward ||= local_to_world_direction(CGLM::Vec3[0, 0, 1])
    end

    def self.destroy_all
      GameObject.objects.dup.each do |object|
        object.destroy! unless object.destroyed?
      end
    end

    def self.update_all(delta_time)
      GameObject.objects.each do |object|
        object.components.each { |component| component.update(delta_time) }
      end

      Component.erase_destroyed_components
      GameObject.erase_destroyed_objects
    end

    def self.mesh_renderers
      @cached_mesh_renderers ||= []
    end

    def self.ui_renderers
      @cached_ui_renderers ||= []
    end

    def self.register_renderers(game_object)
      game_object.renderers.each { |r| mesh_renderers << r }
      game_object.ui_renderers.each { |r| ui_renderers << r }
    end

    def self.unregister_renderers(game_object)
      game_object.renderers.each { |r| mesh_renderers.delete(r) }
      game_object.ui_renderers.each { |r| ui_renderers.delete(r) }
    end

    def self.object_spawned(object)
      objects << object
    end

    def self.objects
      @objects ||= []
    end

    def self.destroyed_objects
      @destroyed_objects ||= []
    end
  end
end
