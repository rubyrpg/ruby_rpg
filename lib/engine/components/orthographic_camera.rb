# frozen_string_literal: true

module Engine::Components
  class OrthographicCamera < Engine::Component
    include Engine::MatrixHelpers
    attr_reader :near, :far

    serialize :width, :height, :far

    def awake
      @near ||= 0
      Engine::Camera.instance = self
    end

    def destroy
      Engine::Camera.instance = nil if Engine::Camera.instance == self
    end

    def matrix
      @matrix ||= projection * view_matrix
    end

    def view_matrix
      view_matrix_from_basis(
        game_object.right,
        game_object.up,
        game_object.forward,
        game_object.world_pos
      )
    end

    def inverse_vp_matrix
      @inverse_vp_matrix ||= matrix.inverse
    end

    def position
      game_object.world_pos
    end

    def projection
      half_w = @width / 2.0
      half_h = @height / 2.0
      CGLM::Mat4.ortho(-half_w, half_w, -half_h, half_h, @near, @far)
    end

    def update(delta_time)
      if game_object.world_transform_version != @cached_transform_version
        @matrix = nil
        @inverse_vp_matrix = nil
      end
      @cached_transform_version = game_object.world_transform_version
    end
  end
end
