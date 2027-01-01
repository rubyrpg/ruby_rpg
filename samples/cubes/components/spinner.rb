# frozen_string_literal: true

module Cubes
  class Spinner < Engine::Component
    serialize :speed

    def update(delta_time)
      game_object.rotation *= CGLM::Quat.from_euler(CGLM::Vec3[0, @speed, 0] * delta_time, degrees: true)
    end
  end
end
