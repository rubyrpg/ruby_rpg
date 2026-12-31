# frozen_string_literal: true

module Engine
  module MatrixHelpers
    def look_at(eye, center, up)
      CGLM::Mat4.look_at(eye, center, up)
    end

    def perspective(fov, aspect, near, far)
      CGLM::Mat4.perspective(fov, aspect, near, far)
    end

    def ortho(left, right, bottom, top, near, far)
      CGLM::Mat4.ortho(left, right, bottom, top, near, far)
    end

    def view_matrix_from_basis(right, up, forward, position)
      CGLM::Mat4.new([
        right[0], up[0], forward[0], 0.0,
        right[1], up[1], forward[1], 0.0,
        right[2], up[2], forward[2], 0.0,
        -right.dot(position), -up.dot(position), -forward.dot(position), 1.0
      ])
    end
  end
end
