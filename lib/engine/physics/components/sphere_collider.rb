# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class SphereCollider < Collider
        serialize :radius

        private

        def normalize_geometry
          @radius = 1.0 if @radius.nil?
        end

        def validate_geometry!
          unless @radius.is_a?(Numeric) && @radius > 0
            raise ArgumentError, "radius must be positive, got #{@radius.inspect}"
          end
        end

        def create_box3d_shape(body, relative_position, relative_rotation)
          center = body_local_center(relative_position, relative_rotation)
          body.create_sphere_shape(radius: @radius.to_f, center: TypeConversion.box3d_vector(center), **shape_options)
        end
      end
    end
  end
end
