# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class Rigidbody < Engine::Component
        BODY_TYPES = %i[static kinematic dynamic].freeze

        serialize :body_type, :linear_velocity, :angular_velocity, :linear_damping, :angular_damping,
                  :gravity_scale, :enable_sleep, :awake, :bullet, :motion_locks

        def awake
          @body_type = normalise_body_type(@body_type || :dynamic)
          @linear_velocity = TypeConversion.vector(@linear_velocity || [0, 0, 0])
          @angular_velocity = TypeConversion.vector(@angular_velocity || [0, 0, 0])
          @linear_damping = 0.0 if @linear_damping.nil?
          @angular_damping = 0.0 if @angular_damping.nil?
          @gravity_scale = 1.0 if @gravity_scale.nil?
          @enable_sleep = true if @enable_sleep.nil?
          @awake = true if @awake.nil?
          @bullet = false if @bullet.nil?
        end

        def start
          Engine::Physics.register_rigidbody(self)
        end

        def destroy
          Engine::Physics.unregister_component(self)
        end

        def body
          return nil unless @body
          unless @body.valid?
            raise "Rigidbody on '#{game_object&.name}' is no longer attached to a valid physics body"
          end

          @body
        end

        def body_type
          body ? body.type : @body_type
        end

        def body_type=(value)
          @body_type = normalise_body_type(value)
          body.type = @body_type if body
        end

        def linear_velocity
          if (attached_body = body)
            @linear_velocity = TypeConversion.vector(attached_body.linear_velocity)
          else
            @linear_velocity
          end
        end

        def linear_velocity=(value)
          @linear_velocity = TypeConversion.vector(value)
          body.linear_velocity = TypeConversion.box3d_vector(@linear_velocity) if body
        end

        def angular_velocity
          if (attached_body = body)
            @angular_velocity = TypeConversion.vector(attached_body.angular_velocity)
          else
            @angular_velocity
          end
        end

        def angular_velocity=(value)
          @angular_velocity = TypeConversion.vector(value)
          body.angular_velocity = TypeConversion.box3d_vector(@angular_velocity) if body
        end

        def linear_damping
          body ? body.linear_damping : @linear_damping
        end

        def linear_damping=(value)
          @linear_damping = value.to_f
          body.linear_damping = @linear_damping if body
        end

        def angular_damping
          body ? body.angular_damping : @angular_damping
        end

        def angular_damping=(value)
          @angular_damping = value.to_f
          body.angular_damping = @angular_damping if body
        end

        def gravity_scale
          body ? body.gravity_scale : @gravity_scale
        end

        def gravity_scale=(value)
          @gravity_scale = value.to_f
          body.gravity_scale = @gravity_scale if body
        end

        def enable_sleep
          body ? body.sleep_enabled? : @enable_sleep
        end

        def enable_sleep=(value)
          @enable_sleep = value
          body.sleep_enabled = @enable_sleep if body
        end

        def awake?
          body ? body.awake? : @awake
        end

        def awake=(value)
          @awake = value
          body.awake = @awake if body
        end

        def bullet?
          body ? body.bullet? : @bullet
        end

        def bullet=(value)
          @bullet = value
          body.bullet = @bullet if body
        end

        def motion_locks
          body ? body.motion_locks : @motion_locks
        end

        def motion_locks=(value)
          @motion_locks = value
          body.motion_locks = value if body
        end

        def mass
          body&.mass
        end

        def apply_force(force, point = nil, wake: true)
          attached_body = body!
          if point
            attached_body.apply_force(TypeConversion.box3d_vector(force), TypeConversion.box3d_vector(point), wake: wake)
          else
            attached_body.apply_force_to_center(TypeConversion.box3d_vector(force), wake: wake)
          end
        end

        def apply_force_to_center(force, wake: true)
          body!.apply_force_to_center(TypeConversion.box3d_vector(force), wake: wake)
        end

        def apply_torque(torque)
          body!.apply_torque(TypeConversion.box3d_vector(torque))
        end

        def apply_linear_impulse(impulse, point = nil, wake: true)
          attached_body = body!
          if point
            attached_body.apply_linear_impulse(TypeConversion.box3d_vector(impulse), TypeConversion.box3d_vector(point), wake: wake)
          else
            attached_body.apply_linear_impulse_to_center(TypeConversion.box3d_vector(impulse), wake: wake)
          end
        end

        def apply_linear_impulse_to_center(impulse, wake: true)
          body!.apply_linear_impulse_to_center(TypeConversion.box3d_vector(impulse), wake: wake)
        end

        def apply_angular_impulse(impulse)
          body!.apply_angular_impulse(TypeConversion.box3d_vector(impulse))
        end

        def _attach_body(body)
          @body = body
        end

        def _body_options(position:, rotation:)
          options = {
            type: @body_type,
            position: TypeConversion.box3d_vector(position),
            rotation: TypeConversion.box3d_quaternion(rotation),
            linear_velocity: TypeConversion.box3d_vector(@linear_velocity),
            angular_velocity: TypeConversion.box3d_vector(@angular_velocity),
            linear_damping: @linear_damping.to_f,
            angular_damping: @angular_damping.to_f,
            gravity_scale: @gravity_scale.to_f,
            enable_sleep: @enable_sleep,
            awake: @awake,
            bullet: @bullet,
            name: game_object.name
          }
          options[:motion_locks] = @motion_locks if @motion_locks
          options
        end

        def _sync_runtime_state(body)
          @linear_velocity = TypeConversion.vector(body.linear_velocity)
          @angular_velocity = TypeConversion.vector(body.angular_velocity)
        end

        private

        def body!
          attached_body = body
          raise "Rigidbody on '#{game_object&.name}' is not attached to a physics body" unless attached_body

          attached_body
        end

        def normalise_body_type(value)
          value = value.to_sym if value.respond_to?(:to_sym)
          unless BODY_TYPES.include?(value)
            raise ArgumentError, "body_type must be one of #{BODY_TYPES.join(', ')}, got #{value.inspect}"
          end

          value
        end
      end
    end
  end
end
