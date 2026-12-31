# frozen_string_literal: true

module Engine
  module StandardObjects
    module Cube
      def self.create(pos: CGLM::Vec3[0, 0, 0], rotation: 0, scale: CGLM::Vec3[1, 1, 1], components: [], material: nil, parent: nil)
        Engine::GameObject.create(
          name: "Cube",
          pos: pos,
          rotation: rotation,
          scale: scale,
          parent: parent,
          components: [
            Engine::Components::MeshRenderer.create(
              mesh: Engine::Mesh.for("cube", source: :engine),
              material: material || StandardObjects.default_material
            ),
            *components
          ]
        )
      end
    end
  end
end
