# frozen_string_literal: true

module ShrinkRacer
  class CarFollower < Engine::Component
    OFFSET = CGLM::Vec3[0, 0.4, -0.8]

    def initialize(target)
      @target = target
    end

    def start
      game_object.pos = target_pos
      game_object.rotation = target_rotation
    end

    def update(delta_time)
      game_object.pos = target_pos
      game_object.rotation = target_rotation
    end

    private

    def target_pos
      @target.local_to_world_coordinate(OFFSET / @target.scale[0])
    end

    def target_rotation
      @target.rotation *
        CGLM::Quat.from_euler(CGLM::Vec3[0, 180, 0], degrees: true) *
        CGLM::Quat.from_axis_angle(game_object.right, 10 * Math::PI / 180)
    end
  end
end
