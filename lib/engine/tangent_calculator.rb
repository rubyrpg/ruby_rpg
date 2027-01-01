# frozen_string_literal: true

module Engine
  class TangentCalculator
    attr_reader :vertices, :normals, :texture_coords

    def initialize(vertices, normals, texture_coords)
      @vertices = vertices
      @normals = normals
      @texture_coords = texture_coords
    end

    def calculate_tangents
      delta_pos1 = @vertices[1] - @vertices[0]
      delta_pos2 = @vertices[2] - @vertices[0]

      delta_uv1 = @texture_coords[1] - @texture_coords[0]
      delta_uv2 = @texture_coords[2] - @texture_coords[0]

      determinant = delta_uv1[0] * delta_uv2[1] - delta_uv1[1] * delta_uv2[0]
      if determinant == 0
        return normals.map { |normal| CGLM::Vec3[0, 0, 0] }
      end

      flat_tangent = (delta_pos1 * delta_uv2[1] - delta_pos2 * delta_uv1[1]) / determinant
      bitangents = normals.map { |normal| normal.cross(flat_tangent).normalize }

      normals.map { |normal| bitangents[0].cross(normal).normalize }
    end
  end
end
