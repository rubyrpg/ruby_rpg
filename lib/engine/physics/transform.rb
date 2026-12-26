# frozen_string_literal: true

module Engine
  module Physics
    module Transform
      module_function

      def vector(value)
        coords = value.respond_to?(:to_a) ? value.to_a : value
        unless coords.is_a?(Array) && coords.length == 3 && coords.all? { |c| c.is_a?(Numeric) }
          raise ArgumentError, "Expected a 3-component numeric vector, got #{value.inspect}"
        end

        Vector[coords[0].to_f, coords[1].to_f, coords[2].to_f]
      end

      def array(value)
        vector(value).to_a
      end

      # Converts an Engine::Quaternion, or a [x, y, z, w] array, to Box3D's
      # [x, y, z, w] quaternion convention.
      def quaternion(value)
        if value.is_a?(Engine::Quaternion)
          engine_quaternion_to_box3d(value)
        elsif value.respond_to?(:to_a)
          coords = value.to_a
          unless coords.is_a?(Array) && coords.length == 4 && coords.all? { |c| c.is_a?(Numeric) }
            raise ArgumentError, "Expected a quaternion as [x, y, z, w], got #{value.inspect}"
          end

          normalize_quaternion(coords.map(&:to_f))
        else
          raise ArgumentError, "Expected a quaternion, got #{value.inspect}"
        end
      end

      def world_position(game_object)
        vector(game_object.world_pos)
      end

      def world_quaternion(game_object)
        x_axis = array(game_object.right.normalize)
        y_axis = array(game_object.up.normalize)
        z_axis = array(game_object.forward.normalize)
        quaternion_from_basis(x_axis, y_axis, z_axis)
      end

      def engine_quaternion_to_box3d(engine_quaternion)
        euler = engine_quaternion.to_euler
        box3d_quaternion_from_euler(euler)
      end

      # Builds a Box3D quaternion from the engine's XYZ Euler angles (degrees).
      def box3d_quaternion_from_euler(euler)
        ex, ey, ez = vector(euler).to_a.map { |degrees| degrees * Math::PI / 180.0 }
        cx = Math.cos(ex)
        sx = Math.sin(ex)
        cy = Math.cos(ey)
        sy = Math.sin(ey)
        cz = Math.cos(ez)
        sz = Math.sin(ez)

        x_axis = [cy * cz, -cy * sz, sy]
        y_axis = [cx * sz + sx * sy * cz, cx * cz - sx * sy * sz, -sx * cy]
        z_axis = [sx * sz - cx * sy * cz, sx * cz + cx * sy * sz, cx * cy]

        quaternion_from_basis(x_axis, y_axis, z_axis)
      end

      def engine_quaternion_from_box3d(quat)
        x_axis, y_axis, z_axis = basis_from_quaternion(quat)

        m = [x_axis, y_axis, z_axis]
        m02 = m[0][2].clamp(-1.0, 1.0)
        ey = Math.asin(m02)

        if m02.abs < 0.9999999
          ex = Math.atan2(-m[1][2], m[2][2])
          ez = Math.atan2(-m[0][1], m[0][0])
        else
          ex = Math.atan2(m[2][1], m[1][1])
          ez = 0.0
        end

        radians_to_degrees = 180.0 / Math::PI
        Engine::Quaternion.from_euler(Vector[ex * radians_to_degrees, ey * radians_to_degrees, ez * radians_to_degrees])
      end

      # Returns the world position/rotation of +game_object+ relative to +owner+.
      def relative_transform(owner, game_object)
        owner_position = world_position(owner)
        owner_rotation = world_quaternion(owner)
        child_position = world_position(game_object)
        child_rotation = world_quaternion(game_object)

        inverse_owner_rotation = quat_conjugate(owner_rotation)
        offset = rotate_array(inverse_owner_rotation, array(child_position - owner_position))
        rotation = quat_mul(inverse_owner_rotation, child_rotation)

        [Vector[*offset], rotation]
      end

      def rotate_vector(quat, value)
        Vector[*rotate_array(quat, array(value))]
      end

      def rotate_array(quat, vector_array)
        qx, qy, qz, qw = quat
        vx, vy, vz = vector_array
        tx = 2.0 * (qy * vz - qz * vy)
        ty = 2.0 * (qz * vx - qx * vz)
        tz = 2.0 * (qx * vy - qy * vx)
        [
          vx + qw * tx + (qy * tz - qz * ty),
          vy + qw * ty + (qz * tx - qx * tz),
          vz + qw * tz + (qx * ty - qy * tx)
        ]
      end

      def quat_mul(a, b)
        ax, ay, az, aw = a
        bx, by, bz, bw = b
        [
          aw * bx + ax * bw + ay * bz - az * by,
          aw * by - ax * bz + ay * bw + az * bx,
          aw * bz + ax * by - ay * bx + az * bw,
          aw * bw - ax * bx - ay * by - az * bz
        ]
      end

      def quat_conjugate(quat)
        x, y, z, w = quat
        [-x, -y, -z, w]
      end

      def quaternions_equal?(a, b, tolerance = 1e-4)
        magnitude = a.zip(b).sum { |av, bv| av * bv }.abs
        (1.0 - magnitude).abs <= tolerance
      end

      def engine_quaternions_equal?(a, b, tolerance = 1e-4)
        quaternions_equal?([a.x, a.y, a.z, a.w], [b.x, b.y, b.z, b.w], tolerance)
      end

      def normalize_quaternion(quat)
        length = Math.sqrt(quat.sum { |component| component * component })
        raise ArgumentError, "Quaternion cannot be zero" if length <= 0.0

        quat.map { |component| component / length }
      end

      def quaternion_from_basis(x_axis, y_axis, z_axis)
        m00, m10, m20 = x_axis
        m01, m11, m21 = y_axis
        m02, m12, m22 = z_axis

        trace = m00 + m11 + m22
        if trace > 0.0
          s = Math.sqrt(trace + 1.0) * 2.0
          w = 0.25 * s
          x = (m21 - m12) / s
          y = (m02 - m20) / s
          z = (m10 - m01) / s
        elsif m00 > m11 && m00 > m22
          s = Math.sqrt(1.0 + m00 - m11 - m22) * 2.0
          w = (m21 - m12) / s
          x = 0.25 * s
          y = (m01 + m10) / s
          z = (m02 + m20) / s
        elsif m11 > m22
          s = Math.sqrt(1.0 + m11 - m00 - m22) * 2.0
          w = (m02 - m20) / s
          x = (m01 + m10) / s
          y = 0.25 * s
          z = (m12 + m21) / s
        else
          s = Math.sqrt(1.0 + m22 - m00 - m11) * 2.0
          w = (m10 - m01) / s
          x = (m02 + m20) / s
          y = (m12 + m21) / s
          z = 0.25 * s
        end

        normalize_quaternion([x, y, z, w])
      end

      def basis_from_quaternion(quat)
        x, y, z, w = normalize_quaternion(quat)
        xx = x * x
        yy = y * y
        zz = z * z
        xy = x * y
        xz = x * z
        yz = y * z
        wx = w * x
        wy = w * y
        wz = w * z

        [
          [1.0 - 2.0 * (yy + zz), 2.0 * (xy + wz), 2.0 * (xz - wy)],
          [2.0 * (xy - wz), 1.0 - 2.0 * (xx + zz), 2.0 * (yz + wx)],
          [2.0 * (xz + wy), 2.0 * (yz - wx), 1.0 - 2.0 * (xx + yy)]
        ]
      end
    end
  end
end
