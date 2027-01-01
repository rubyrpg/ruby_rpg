# frozen_string_literal: true

module Engine
  module Physics
    module TypeConversion
      module_function

      def quaternion(value)
        coords = value.respond_to?(:to_a) ? value.to_a : value
        unless coords.is_a?(Array) && coords.length == 4 && coords.all? { |c| c.is_a?(Numeric) }
          raise ArgumentError, "Expected a quaternion as [x, y, z, w], got #{value.inspect}"
        end

        Engine::Quaternion.from_xyzw(*coords.map(&:to_f)).normalize
      end

      def box3d_quaternion(quaternion)
        return quaternion if quaternion.is_a?(CGLM::Quat)

        x, y, z, w = quaternion.to_xyzw
        CGLM::Quat.from_xyzw(x, y, z, w)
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
    end
  end
end
