# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class CapsuleCollider < Collider
        serialize :radius, :height

        private

        def initialize_shape
          @radius = 0.5 if @radius.nil?
          @height = 2.0 if @height.nil?
        end

        def validate_geometry!
          unless @radius.is_a?(Numeric) && @radius > 0
            raise ArgumentError, "radius must be positive, got #{@radius.inspect}"
          end
          unless @height.is_a?(Numeric) && @height >= @radius * 2
            raise ArgumentError, "height must be at least twice the radius, got #{@height.inspect}"
          end
        end

        def create_box3d_shape(body, relative_position, relative_rotation)
          center = body_local_center(relative_position, relative_rotation)
          half_segment = (@height / 2.0) - @radius
          axis = Engine::Quaternion.from_xyzw(*relative_rotation).rotate(Vector[0, half_segment, 0])
          center1 = center - axis
          center2 = center + axis

          body.create_capsule_shape(
            radius: @radius.to_f,
            center1: Transform.array(center1),
            center2: Transform.array(center2),
            **shape_options
          )
        end
      end
    end
  end
end
