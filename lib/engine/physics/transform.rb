# frozen_string_literal: true

module Engine
  module Physics
    module Transform
      module_function

      def vector(value)
        coords = value.respond_to?(:to_a) ? value.to_a : value
        unless coords.is_a?(Array) && coords.length == 3 && coords.all? { |c| c.is_a?(Numeric) }
          raise ArgumentError, "Expected a 3-component numeric vector, got #{value.inspect}"
        end

        Vector[coords[0].to_f, coords[1].to_f, coords[2].to_f]
      end

      def array(value)
        vector(value).to_a
      end

      def quaternion_from_box3d(value)
        coords = value.respond_to?(:to_a) ? value.to_a : value
        unless coords.is_a?(Array) && coords.length == 4 && coords.all? { |c| c.is_a?(Numeric) }
          raise ArgumentError, "Expected a quaternion as [x, y, z, w], got #{value.inspect}"
        end

        Engine::Quaternion.from_xyzw(*coords.map(&:to_f)).normalize
      end

      def quaternion_to_box3d(quaternion)
        quaternion.to_xyzw
      end

      def world_position(game_object)
        vector(game_object.world_pos)
      end

      def world_quaternion(game_object)
        engine_quaternion_to_physics(game_object.world_rotation)
      end

      # Converts an engine rotation quaternion into the physics-space rotation
      # that produces the same world orientation.
      def engine_quaternion_to_physics(engine_quaternion)
        engine_quaternion.conjugate
      end

      # Converts a physics-space rotation quaternion into an Engine::Quaternion
      # suitable for assigning to GameObject#rotation.
      def physics_quaternion_to_engine(physics_quaternion)
        physics_quaternion.conjugate
      end

      # Returns the world position/rotation of +game_object+ relative to +owner+.
      def relative_transform(owner, game_object)
        owner_position = world_position(owner)
        owner_rotation = world_quaternion(owner)
        child_position = world_position(game_object)
        child_rotation = world_quaternion(game_object)

        inverse_owner_rotation = owner_rotation.conjugate
        offset = inverse_owner_rotation.rotate(child_position - owner_position)
        rotation = inverse_owner_rotation * child_rotation

        [offset, rotation]
      end
    end
  end
end
