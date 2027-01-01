# frozen_string_literal: true

module Engine
  module MatrixHelpers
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
