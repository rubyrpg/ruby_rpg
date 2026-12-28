# frozen_string_literal: true

module Engine
  module Physics
    module TypeConversion
      module_function

      def vector(value)
        coords =
          if value.is_a?(Vector) || value.is_a?(Array)
            value
          elsif value.respond_to?(:to_a)
            value.to_a
          else
            value
          end

        unless (coords.is_a?(Vector) || coords.is_a?(Array)) &&
               coords.size == 3 &&
               coords[0].is_a?(Numeric) && coords[1].is_a?(Numeric) && coords[2].is_a?(Numeric)
          raise ArgumentError, "Expected a 3-component numeric vector, got #{value.inspect}"
        end

        Vector[coords[0].to_f, coords[1].to_f, coords[2].to_f]
      end

      def quaternion(value)
        coords = value.respond_to?(:to_a) ? value.to_a : value
        unless coords.is_a?(Array) && coords.length == 4 && coords.all? { |c| c.is_a?(Numeric) }
          raise ArgumentError, "Expected a quaternion as [x, y, z, w], got #{value.inspect}"
        end

        Engine::Quaternion.from_xyzw(*coords.map(&:to_f)).normalize
      end

      def box3d_quaternion(quaternion)
        quaternion.to_xyzw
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
