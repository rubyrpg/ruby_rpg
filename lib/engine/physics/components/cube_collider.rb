# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class CubeCollider < Collider
        serialize :half_extents, :rotation

        private

        def initialize_shape
          @half_extents = Transform.vector(@half_extents || [0.5, 0.5, 0.5])
          @rotation = Engine::Quaternion.new(1, 0, 0, 0) if @rotation.nil?
        end

        def validate_geometry!
          unless @half_extents.all? { |extent| extent > 0 }
            raise ArgumentError, "half_extents must all be positive, got #{@half_extents.to_a.inspect}"
          end
        end

        def create_box3d_shape(body, relative_position, relative_rotation)
          center = body_local_center(relative_position, relative_rotation)
          relative_quaternion = Engine::Quaternion.from_xyzw(*relative_rotation)
          local_quaternion = Engine::Quaternion.from_xyzw(*Transform.quaternion(@rotation))
          rotation = (relative_quaternion * local_quaternion).to_xyzw
          body.create_box_shape(
            half_extents: Transform.array(@half_extents),
            center: Transform.array(center),
            rotation: rotation,
            **shape_options
          )
        end
      end
    end
  end
end
