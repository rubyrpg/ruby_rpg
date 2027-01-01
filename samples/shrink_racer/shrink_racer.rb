require_relative "../../lib/ruby_rpg"
require "pry"

Engine.start(debug_key: Engine::Input::KEY_BACKSPACE, fullscreen_key: Engine::Input::KEY_F) do
  include ShrinkRacer

  Rendering::RenderPipeline.set_skybox_colors(
    ground: CGLM::Vec3[0.15, 0.1, 0.1],
    horizon: CGLM::Vec3[0.6, 0.3, 0.25],
    sky: CGLM::Vec3[0.08, 0.05, 0.2]
  )

  # Add post-processing effects
  Rendering::PostProcessingEffect.add(
    Rendering::PostProcessingEffect.ssr(max_steps: 128, max_ray_distance: 12.8, thickness: 0.5, ray_offset: 0.05)
  )
  Rendering::PostProcessingEffect.add(
    Rendering::PostProcessingEffect.bloom(threshold: 2.0, intensity: 0.2, blur_passes: 3, blur_scale: 3.0)
  )
  Rendering::PostProcessingEffect.add(
    Rendering::PostProcessingEffect.depth_of_field(focus_distance: 10, focus_range: 10)
  )


  # RoadTrack.create_gallery
  track = RoadTrack::TRACKS[:track_3]
  RoadTrack.create(track)

  car = Car.create_suv(track[:start_pos], track[:start_rot])

  Engine::GameObject.create(
    name: "Direction Light",
    rotation: CGLM::Vec3[-60, 180, 30],
    components: [
      Engine::Components::DirectionLight.create(
        colour: CGLM::Vec3[1.0, 0.6, 0.4],  # warm orange-pink twilight
        cast_shadows: true,
        shadow_distance: 20.0
      ),
    ])

  coin_counter = UIText.create(CGLM::Vec3[100, 1080 - 100, 0], CGLM::Vec3[0, 0, 0], 100, " ")
  Engine::GameObject.create(
    name: "Game Controller",
    components: [
      GameController.new(coin_counter.ui_renderers[0]),
    ],
  )

  CameraObject.create(car)
  #CameraObject.debug_camera
end
