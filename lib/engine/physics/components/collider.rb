# frozen_string_literal: true

module Engine
  module Physics
    module Components
      class Collider < Engine::Component
        DEFAULT_CATEGORY_BITS = (2**64) - 1

        serialize :center, :density, :friction, :restitution, :rolling_resistance, :sensor,
                  :contact_events, :sensor_events, :hit_events,
                  :category_bits, :mask_bits, :group_index

        attr_reader :shape

        def awake
          @center = Transform.vector(@center || [0, 0, 0])
          @density = 1000.0 if @density.nil?
          @friction = 0.6 if @friction.nil?
          @restitution = 0.0 if @restitution.nil?
          @rolling_resistance = 0.0 if @rolling_resistance.nil?
          @sensor = false if @sensor.nil?
          @contact_events = true if @contact_events.nil?
          @sensor_events = true if @sensor_events.nil?
          @hit_events = true if @hit_events.nil?
          @category_bits = DEFAULT_CATEGORY_BITS if @category_bits.nil?
          @mask_bits = DEFAULT_CATEGORY_BITS if @mask_bits.nil?
          @group_index = 0 if @group_index.nil?

          initialize_shape
          validate_geometry!
          @callbacks ||= Hash.new { |hash, key| hash[key] = [] }
        end

        def start
          Engine::Physics.register_collider(self)
        end

        def destroy
          Engine::Physics.unregister_component(self)
        end

        def contact_begin(&block)
          register_callback(:contact_begin, &block)
        end

        def contact_end(&block)
          register_callback(:contact_end, &block)
        end

        def contact_hit(&block)
          register_callback(:contact_hit, &block)
        end

        def sensor_begin(&block)
          register_callback(:sensor_begin, &block)
        end

        def sensor_end(&block)
          register_callback(:sensor_end, &block)
        end

        alias on_contact_begin contact_begin
        alias on_contact_end contact_end
        alias on_contact_hit contact_hit
        alias on_sensor_begin sensor_begin
        alias on_sensor_end sensor_end

        def off(event_type, block = nil)
          callbacks = @callbacks && @callbacks[event_type]
          return unless callbacks

          block ? callbacks.delete(block) : callbacks.clear
        end

        def off_contact_begin(block = nil)
          off(:contact_begin, block)
        end

        def off_contact_end(block = nil)
          off(:contact_end, block)
        end

        def off_contact_hit(block = nil)
          off(:contact_hit, block)
        end

        def off_sensor_begin(block = nil)
          off(:sensor_begin, block)
        end

        def off_sensor_end(block = nil)
          off(:sensor_end, block)
        end

        def body
          @shape&.body
        end

        def _callbacks_for(type)
          @callbacks ? (@callbacks[type] || []) : []
        end

        def _attach_shape(shape)
          @shape = shape
        end

        def _detach_shape
          shape = @shape
          @shape = nil
          shape
        end

        def _create_box3d_shape(body, relative_position, relative_rotation)
          create_box3d_shape(body, relative_position, relative_rotation)
        end

        private

        def initialize_shape
        end

        def validate_geometry!
        end

        def create_box3d_shape(_body, _relative_position, _relative_rotation)
          raise NotImplementedError
        end

        def shape_options
          {
            density: @density.to_f,
            friction: @friction.to_f,
            restitution: @restitution.to_f,
            rolling_resistance: @rolling_resistance.to_f,
            sensor: @sensor,
            enable_contact_events: @contact_events,
            enable_sensor_events: @sensor_events,
            enable_hit_events: @hit_events,
            category_bits: @category_bits,
            mask_bits: @mask_bits,
            group_index: @group_index
          }
        end

        def body_local_center(relative_position, relative_rotation)
          relative_position + Transform.rotate_vector(relative_rotation, @center)
        end

        def register_callback(type, &block)
          raise ArgumentError, "a block is required" unless block

          @callbacks ||= Hash.new { |hash, key| hash[key] = [] }
          @callbacks[type] << block
          block
        end
      end
    end
  end
end
