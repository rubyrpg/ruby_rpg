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

      # Converts an Engine::Quaternion (or Box3D [x, y, z, w] array) into the
      # physics-space quaternion used by Box3D.
      def quaternion(value)
        if value.is_a?(Engine::Quaternion)
          engine_quaternion_to_physics(value)
        else
          quaternion_from_box3d(value)
        end
      end

      def world_position(game_object)
        vector(game_object.world_pos)
      end

      def world_quaternion(game_object)
        Engine::Quaternion.from_basis(
          game_object.right.normalize,
          game_object.up.normalize,
          game_object.forward.normalize
        )
      end

      # Converts an engine visual rotation quaternion into the physics-space
      # rotation that produces the same world orientation.
      def engine_quaternion_to_physics(engine_quaternion)
        physics_quaternion_from_euler(engine_quaternion.to_euler)
      end

      # Builds a physics-space rotation quaternion from the engine's XYZ Euler
      # angles (degrees).
      def physics_quaternion_from_euler(euler)
        ex, ey, ez = vector(euler).to_a.map { |degrees| degrees * Math::PI / 180.0 }
        cx = Math.cos(ex)
        sx = Math.sin(ex)
        cy = Math.cos(ey)
        sy = Math.sin(ey)
        cz = Math.cos(ez)
        sz = Math.sin(ez)

        x_axis = [cy * cz, -cy * sz, sy]
        y_axis = [cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy]
        z_axis = [sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy]

        Engine::Quaternion.from_basis(x_axis, y_axis, z_axis)
      end

      # Converts a physics-space rotation quaternion into an Engine::Quaternion
      # suitable for assigning to GameObject#rotation.
      def physics_quaternion_to_engine(physics_quaternion)
        x_axis, y_axis, z_axis = physics_quaternion.basis.map(&:to_a)

        m = [x_axis, y_axis, z_axis]
        m02 = m[0][2].clamp(-1.0, 1.0)
        ey = Math.asin(m02)

        if m02.abs < 0.9999999
          ex = Math.atan2(-m[1][2], m[2][2])
          ez = Math.atan2(-m[0][1], m[0][0])
        else
          ex = Math.atan2(m[2][1], m[1][1])
          ez = 0.0
        end

        radians_to_degrees = 180.0 / Math::PI
        Engine::Quaternion.from_euler(Vector[ex * radians_to_degrees, ey * radians_to_degrees, ez * radians_to_degrees])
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
