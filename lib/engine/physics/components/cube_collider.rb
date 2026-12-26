# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class CubeCollider < Collider
        serialize :half_extents, :rotation

        private

        def normalize_geometry
          @half_extents = TypeConversion.vector(@half_extents || [0.5, 0.5, 0.5])
          @rotation = Engine::Quaternion.new(1, 0, 0, 0) if @rotation.nil?
        end

        def validate_geometry!
          unless @half_extents.all? { |extent| extent > 0 }
            raise ArgumentError, "half_extents must all be positive, got #{@half_extents.to_a.inspect}"
          end
        end

        def create_box3d_shape(body, relative_position, relative_rotation)
          center = body_local_center(relative_position, relative_rotation)
          local_quaternion = TypeConversion.engine_quaternion_to_physics(@rotation)
          rotation = relative_rotation * local_quaternion
          body.create_box_shape(
            half_extents: TypeConversion.box3d_vector(@half_extents),
            center: TypeConversion.box3d_vector(center),
            rotation: TypeConversion.box3d_quaternion(rotation),
            **shape_options
          )
        end
      end
    end
  end
end
