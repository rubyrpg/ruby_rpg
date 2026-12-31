# frozen_string_literal: true

module Cubes
  module Teapot
    def self.create(pos, rotation, size)
      Engine::GameObject.create(
        name: "Cube",
        pos: pos,
        rotation: rotation,
        scale: CGLM::Vec3[size, size, size],
        components: [
          Engine::Components::MeshRenderer.create(
            mesh: Engine::Mesh.for("assets/teapot"),
            material: material,
          ),
        ]
      )
    end

    private

    def self.material
      @material ||=
        begin
          material = Engine::Material.create(shader: Engine::Shader.default)
          material.set_texture("image", Engine::Texture.for("assets/chessboard.png"))
          material.set_texture("normalMap", Engine::Texture.for("assets/brick_normal.png"))
          material.set_float("diffuseStrength", 0.5)
          material.set_float("specularStrength", 0.7)
          material.set_float("specularPower", 32.0)
          material.set_vec3("ambientLight", CGLM::Vec3[0.02, 0.02, 0.02])
          material
        end
    end
  end
end
