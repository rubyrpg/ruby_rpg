# frozen_string_literal: true

module Engine::Components
  class PointLight < Engine::Component
    include Engine::MatrixHelpers

    NR_SHADOW_CASTING_POINT_LIGHTS = 4

    # Cubemap face directions: +X, -X, +Y, -Y, +Z, -Z
    CUBE_DIRECTIONS = [
      { dir: CGLM::Vec3[1, 0, 0],  up: CGLM::Vec3[0, -1, 0] },   # +X
      { dir: CGLM::Vec3[-1, 0, 0], up: CGLM::Vec3[0, -1, 0] },   # -X
      { dir: CGLM::Vec3[0, 1, 0],  up: CGLM::Vec3[0, 0, 1] },    # +Y
      { dir: CGLM::Vec3[0, -1, 0], up: CGLM::Vec3[0, 0, -1] },   # -Y
      { dir: CGLM::Vec3[0, 0, 1],  up: CGLM::Vec3[0, -1, 0] },   # +Z
      { dir: CGLM::Vec3[0, 0, -1], up: CGLM::Vec3[0, -1, 0] }    # -Z
    ].freeze

    serialize :range, :colour, :cast_shadows

    attr_accessor :range, :colour, :cast_shadows, :shadow_layer_index

    def awake
      @range ||= 300
      @colour ||= [1.0, 1.0, 1.0]
      @cast_shadows = false if @cast_shadows.nil?
      @shadow_layer_index = nil
      @cached_light_space_matrices = nil
    end

    def start
      PointLight.point_lights << self
    end

    def destroy!
      PointLight.point_lights.delete(self)
    end

    def update(delta_time)
      @cached_light_space_matrices = nil if @cast_shadows
    end

    def position
      game_object.world_pos
    end

    def shadow_near
      @range * 0.01
    end

    def shadow_far
      @range * 2.0
    end

    def light_space_matrices
      @cached_light_space_matrices ||= compute_light_space_matrices
    end

    def self.point_lights
      @point_lights ||= []
    end

    def self.shadow_casting_lights
      point_lights.select(&:cast_shadows).take(NR_SHADOW_CASTING_POINT_LIGHTS)
    end

    private

    def compute_light_space_matrices
      light_pos = position
      proj = perspective(Math::PI / 2.0, 1.0, shadow_near, shadow_far)

      CUBE_DIRECTIONS.map do |face|
        target = light_pos + face[:dir]
        view = look_at(light_pos, target, face[:up])
        proj * view
      end
    end
  end
end
