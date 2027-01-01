# frozen_string_literal: true

module Engine::Components
  class PerspectiveCamera < Engine::Component
    include Engine::MatrixHelpers

    serialize :fov, :aspect, :near, :far

    attr_reader :near, :far

    def awake
      Engine::Camera.instance = self
    end

    def destroy
      Engine::Camera.instance = nil if Engine::Camera.instance == self
    end

    def matrix
      @matrix ||= projection * view_matrix
    end

    def inverse_vp_matrix
      @inverse_vp_matrix ||= matrix.inverse
    end

    def position
      game_object.world_pos
    end

    def projection
      fov_radians = @fov * Math::PI / 180.0
      CGLM::Mat4.perspective(fov_radians, @aspect, @near, @far)
    end

    def view_matrix
      view_matrix_from_basis(
        game_object.right,
        game_object.up,
        game_object.forward,
        game_object.world_pos
      )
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
