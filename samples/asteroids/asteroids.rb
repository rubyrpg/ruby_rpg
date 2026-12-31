require_relative "../../lib/ruby_rpg"
require "pry"

Engine.start(debug_key: Engine::Input::KEY_BACKSPACE, fullscreen_key: Engine::Input::KEY_F) do
  include Asteroids

  Rendering::RenderPipeline.set_skybox_colors(
    ground: CGLM::Vec3[0, 0, 0],
    horizon: CGLM::Vec3[0, 0, 0],
    sky: CGLM::Vec3[0, 0, 0]
  )
  Ship.create(CGLM::Vec3[Engine::Window.width / 2, Engine::Window.height / 2, 0], 20)
  OnscreenUI.create

  Engine::GameObject.create(
    name: "Camera",
    pos: CGLM::Vec3[Engine::Window.framebuffer_width / 2, Engine::Window.framebuffer_height / 2, 0],
    components: [
      Engine::Components::OrthographicCamera.create(
        width: Engine::Window.framebuffer_width, height: Engine::Window.framebuffer_height, far: 1000
      )
    ]
  )

  10.times do
    Asteroid.create(
      CGLM::Vec3[rand(Engine::Window.framebuffer_width), rand(Engine::Window.framebuffer_height), 0],
      rand(360),
      rand(50..100)
    )
  end
end
