# frozen_string_literal: true

module ShrinkRacer
  module Car
    def self.create_suv(pos, rotation)
      spinner = SpinEffect.create
      parent = Engine::GameObject.create(
        name: "Car",
        pos: pos,
        rotation: rotation,
        scale: CGLM::Vec3[0.1, 0.1, 0.1],
        components: [
          CarCollider.new(1.0),
          CarController.new(spinner),
        ]
      )
      suv = Engine::GameObject.create(
        name: "SUV",
        pos: CGLM::Vec3[0, 0, 0],
        rotation: CGLM::Vec3[0, 0, 0],
        scale: CGLM::Vec3[1, 1, 1],
        components: [
          spinner,
          Engine::Components::MeshRenderer.create(
            mesh: Engine::Mesh.for("assets/cars/suv"),
            material: material
          ),
        ],
        parent: parent
      )

      # Headlights - parented to SUV so they spin with the car
      Engine::GameObject.create(
        name: "Headlight Left",
        pos: CGLM::Vec3[-0.75, 1, 0],
        rotation: CGLM::Vec3[0, 0, 0],
        parent: suv,
        components: [
          Engine::Components::SpotLight.create(
            range: 30,
            colour: CGLM::Vec3[0.03, 0.028, 0.024],
            inner_angle: 0,
            outer_angle: 10,
            cast_shadows: true
          )
        ]
      )
      Engine::GameObject.create(
        name: "Headlight Right",
        pos: CGLM::Vec3[0.75, 1, 0],
        rotation: CGLM::Vec3[0, 0, 0],
        parent: suv,
        components: [
          Engine::Components::SpotLight.create(
            range: 30,
            colour: CGLM::Vec3[0.03, 0.028, 0.024],
            inner_angle: 0,
            outer_angle: 10,
            cast_shadows: true
          )
        ]
      )

      parent
    end

    private

    def self.material
      @material ||=
        begin
          material = Engine::Material.create(shader: Engine::Shader.default)
          material.set_texture("image", Engine::Texture.for("assets/cars/Textures/colormap.png"))
          material.set_texture("normalMap", nil)
          material.set_float("diffuseStrength", 0.5)
          material.set_float("specularStrength", 0.6)
          material.set_float("specularPower", 32.0)
          material.set_vec3("ambientLight", CGLM::Vec3[0.25, 0.2, 0.35])
          material
        end
    end
  end
end
