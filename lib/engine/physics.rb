# frozen_string_literal: true

require "box3d_bindings"
require_relative "physics/type_conversion"

module Engine
  module Physics
    class NestedRigidbodyError < StandardError; end

    ContactBeginEvent = Data.define(:a, :b)
    ContactEndEvent = Data.define(:a, :b)
    ContactHitEvent = Data.define(:a, :b, :point, :normal, :approach_speed)
    SensorBeginEvent = Data.define(:sensor, :visitor)
    SensorEndEvent = Data.define(:sensor, :visitor)
    RaycastHit = Data.define(:collider, :shape, :point, :normal, :fraction, :distance)

    Entry = Struct.new(:owner, :body, :rigidbody, :components, :last_position, :last_rotation, keyword_init: true)

    EVENT_TYPES = %i[contact_begin contact_end contact_hit sensor_begin sensor_end].freeze
    POSITION_TOLERANCE = 1e-5
    ROTATION_TOLERANCE = 1e-4

    @world = nil
    @gravity = Vector[0.0, -9.81, 0.0]
    @sub_steps = 4
    @entries = {}
    @shape_owners = {}
    @listeners = Hash.new { |hash, key| hash[key] = [] }

    class << self
      def world
        @world = nil if @world && !@world.valid?
        @world ||= Box3D::World.new(gravity: @gravity)
      end

      def gravity
        @gravity.dup
      end

      def gravity=(value)
        @gravity = TypeConversion.vector(value)
        @world.gravity = @gravity if @world&.valid?
      end

      def sub_steps
        @sub_steps
      end

      def sub_steps=(value)
        unless value.is_a?(Integer) && value > 0
          raise ArgumentError, "sub_steps must be a positive integer, got #{value.inspect}"
        end

        @sub_steps = value
      end

      def step(delta_time)
        raise ArgumentError, "delta_time must be numeric" unless delta_time.is_a?(Numeric)
        return unless delta_time > 0
        return unless @world&.valid?

        sync_to_bodies
        @world.step(delta_time.to_f, @sub_steps)
        dispatch_events
        sync_from_bodies
      end

      def reset!
        cleanup_world
        @world = nil
        @gravity = Vector[0.0, -9.81, 0.0]
        @sub_steps = 4
        @entries = {}
        @shape_owners = {}
        @listeners = Hash.new { |hash, key| hash[key] = [] }
      end

      def subscribe(event_type, &block)
        event_type = normalize_event_type(event_type)
        raise ArgumentError, "a block is required" unless block

        @listeners[event_type] << block
        block
      end

      def unsubscribe(event_type, block = nil)
        event_type = normalize_event_type(event_type)
        if block
          @listeners[event_type].delete(block)
        else
          @listeners.delete(event_type)
        end
      end

      EVENT_TYPES.each do |event_type|
        define_method("subscribe_#{event_type}") do |&block|
          subscribe(event_type, &block)
        end

        define_method("unsubscribe_#{event_type}") do |block = nil|
          unsubscribe(event_type, block)
        end
      end

      def raycast(origin, direction, max_distance: 100.0, mask_bits: nil, category_bits: nil)
        unless max_distance.is_a?(Numeric) && max_distance > 0
          raise ArgumentError, "max_distance must be positive, got #{max_distance.inspect}"
        end

        direction_vector = TypeConversion.vector(direction)
        if direction_vector.magnitude <= 0.0
          raise ArgumentError, "direction must be non-zero"
        end

        translation = direction_vector.normalize * max_distance
        cast_ray(origin, translation, mask_bits: mask_bits, category_bits: category_bits)
      end

      def cast_ray(origin, translation, mask_bits: nil, category_bits: nil)
        origin = TypeConversion.vector(origin) unless native_vector?(origin)
        translation = TypeConversion.vector(translation) unless native_vector?(translation)

        tx = translation[0]
        ty = translation[1]
        tz = translation[2]
        length_squared = tx * tx + ty * ty + tz * tz
        raise ArgumentError, "translation must be non-zero" if length_squared <= 0.0

        return nil unless @world&.valid?
        return nil if @entries.empty?

        hit = cast_ray_closest(origin, translation, mask_bits, category_bits)
        return nil unless hit

        shape, point, normal, fraction = hit
        RaycastHit.new(
          collider: @shape_owners[shape],
          shape: shape,
          point: point,
          normal: normal,
          fraction: fraction,
          distance: fraction * Math.sqrt(length_squared)
        )
      end

      def register_rigidbody(rigidbody)
        game_object = rigidbody.game_object
        validate_nested_rigidbody!(game_object)

        entry = @entries[game_object.object_id] || create_entry(game_object)
        if entry.rigidbody && entry.rigidbody != rigidbody
          raise NestedRigidbodyError, "GameObject '#{game_object.name}' already has a Rigidbody"
        end

        entry.rigidbody ||= rigidbody
        entry.components << rigidbody unless entry.components.include?(rigidbody)
        rigidbody._attach_body(entry.body)
      end

      def register_collider(collider)
        game_object = collider.game_object
        if game_object.components.any? { |component| component.is_a?(Components::Rigidbody) }
          validate_nested_rigidbody!(game_object)
        end

        owner = body_owner_for(game_object)
        entry = @entries[owner.object_id] || create_entry(owner)
        entry.components << collider

        owner_position = owner.world_pos
        owner_rotation = TypeConversion.engine_quaternion_to_physics(owner.world_rotation)
        collider_position = game_object.world_pos
        collider_rotation = TypeConversion.engine_quaternion_to_physics(game_object.world_rotation)

        inverse_owner_rotation = owner_rotation.conjugate
        relative_position = inverse_owner_rotation.rotate(collider_position - owner_position)
        relative_rotation = inverse_owner_rotation * collider_rotation

        shape = collider._create_box3d_shape(entry.body, relative_position, relative_rotation)
        @shape_owners[shape] = collider
        collider._attach_shape(shape)
      end

      def unregister_component(component)
        entry = @entries.values.find { |candidate| candidate.components.include?(component) }
        return unless entry

        entry.components.delete(component)

        if component.is_a?(Components::Collider)
          shape = component._detach_shape
          if shape
            @shape_owners.delete(shape)
            destroy_shape(shape)
          end
        end

        destroy_entry(entry) if entry.components.empty?
      end

      private

      # Box3D accepts Vector and Array directly; values matching this fast path
      # are passed through without allocating a replacement Vector.
      def native_vector?(value)
        return false unless value.is_a?(Vector) || value.is_a?(Array)
        return false unless value.size == 3

        (value[0].is_a?(Float) || value[0].is_a?(Integer)) &&
          (value[1].is_a?(Float) || value[1].is_a?(Integer)) &&
          (value[2].is_a?(Float) || value[2].is_a?(Integer))
      end

      def cast_ray_closest(origin, translation, mask_bits, category_bits)
        if mask_bits.nil? && category_bits.nil?
          @world.cast_ray_closest_raw(origin, translation)
        elsif category_bits.nil?
          @world.cast_ray_closest_raw(origin, translation, mask_bits: mask_bits)
        elsif mask_bits.nil?
          @world.cast_ray_closest_raw(origin, translation, category_bits: category_bits)
        else
          @world.cast_ray_closest_raw(origin, translation, mask_bits: mask_bits, category_bits: category_bits)
        end
      end

      def normalize_event_type(event_type)
        event_type = event_type.to_sym
        unless EVENT_TYPES.include?(event_type)
          raise ArgumentError, "Unknown physics event '#{event_type}'. Expected one of #{EVENT_TYPES.join(', ')}"
        end
        event_type
      end

      def validate_nested_rigidbody!(game_object)
        ancestor = game_object.parent
        while ancestor
          if ancestor.components.any? { |component| component.is_a?(Components::Rigidbody) }
            raise NestedRigidbodyError,
                  "GameObject '#{game_object.name}' cannot have a Rigidbody because its ancestor '#{ancestor.name}' already has one"
          end
          ancestor = ancestor.parent
        end
      end

      def body_owner_for(game_object)
        current = game_object
        while current
          return current if current.components.any? { |component| component.is_a?(Components::Rigidbody) }
          current = current.parent
        end
        game_object
      end

      def create_entry(owner)
        position = owner.world_pos
        rotation = TypeConversion.engine_quaternion_to_physics(owner.world_rotation)
        rigidbody = owner.components.find { |component| component.is_a?(Components::Rigidbody) }

        body =
          if rigidbody
            world.create_body(**rigidbody._body_options(position: position, rotation: rotation))
          else
            world.create_body(
              type: :static,
              position: position,
              rotation: TypeConversion.box3d_quaternion(rotation),
              name: owner.name
            )
          end

        entry = Entry.new(
          owner: owner,
          body: body,
          rigidbody: rigidbody,
          components: [],
          last_position: position,
          last_rotation: rotation
        )
        @entries[owner.object_id] = entry
        rigidbody&._attach_body(body)
        entry
      end

      def destroy_entry(entry)
        @entries.delete(entry.owner.object_id)
        begin
          entry.body.destroy if entry.body.valid?
        rescue Box3D::Error
          nil
        end
      end

      def destroy_shape(shape)
        shape.destroy if shape.valid?
      rescue Box3D::Error
        nil
      end

      def cleanup_world
        return unless @world&.valid?

        @entries.values.each do |entry|
          destroy_entry(entry)
        end
        @entries = {}
        @shape_owners = {}
        @world.destroy
      rescue Box3D::Error
        nil
      end

      def sync_to_bodies
        @entries.values.each do |entry|
          body = entry.body
          next unless body.valid?

          game_object = entry.owner
          next if game_object.destroyed?

          current_position = game_object.world_pos
          current_rotation = TypeConversion.engine_quaternion_to_physics(game_object.world_rotation)

          moved = (current_position - entry.last_position).magnitude > POSITION_TOLERANCE
          rotated = !current_rotation.same_rotation?(entry.last_rotation)
          next unless moved || rotated

          body.position = current_position if moved
          body.rotation = TypeConversion.box3d_quaternion(current_rotation) if rotated
          body.awake = true if body.type == :dynamic

          entry.last_position = current_position
          entry.last_rotation = current_rotation
        end
      end

      def sync_from_bodies
        @entries.values.each do |entry|
          body = entry.body
          next unless body.valid?

          game_object = entry.owner
          next if game_object.destroyed?

          world_position = body.position
          world_rotation = TypeConversion.quaternion(body.rotation)

          if game_object.parent
            parent = game_object.parent
            local_position = parent.world_to_local_coordinate(world_position)
            parent_rotation = TypeConversion.engine_quaternion_to_physics(parent.world_rotation)
            local_rotation = parent_rotation.conjugate * world_rotation
            engine_rotation = TypeConversion.physics_quaternion_to_engine(local_rotation)
          else
            local_position = world_position
            engine_rotation = TypeConversion.physics_quaternion_to_engine(world_rotation)
          end

          apply_local_transform(game_object, local_position, engine_rotation)

          entry.last_position = world_position
          entry.last_rotation = world_rotation
          entry.rigidbody&._sync_runtime_state(body)
        end
      end

      def apply_local_transform(game_object, position, rotation)
        if (position - game_object.pos).magnitude > POSITION_TOLERANCE
          game_object.pos = position
        end

        unless game_object.rotation.same_rotation?(rotation, ROTATION_TOLERANCE)
          game_object.rotation = rotation
        end
      end

      def dispatch_events
        return unless @world&.valid?

        begin
          contact_begins = build_contact_events(:contact_begin, @world.contact_begin_events)
          contact_ends = build_contact_events(:contact_end, @world.contact_end_events)
          contact_hits = build_hit_events(@world.contact_hit_events)
          sensor_begins = build_sensor_events(:sensor_begin, @world.sensor_begin_events)
          sensor_ends = build_sensor_events(:sensor_end, @world.sensor_end_events)
        rescue Box3D::Error
          return
        end

        dispatch_contact_events(:contact_begin, contact_begins)
        dispatch_contact_events(:contact_end, contact_ends)
        dispatch_hit_events(contact_hits)
        dispatch_sensor_events(:sensor_begin, sensor_begins)
        dispatch_sensor_events(:sensor_end, sensor_ends)
      end

      def build_contact_events(type, raw_events)
        event_class = type == :contact_begin ? ContactBeginEvent : ContactEndEvent
        raw_events.filter_map do |event|
          a = @shape_owners[event.shape_a]
          b = @shape_owners[event.shape_b]
          next unless a && b

          event_class.new(a: a, b: b)
        end
      end

      def build_hit_events(raw_events)
        raw_events.filter_map do |event|
          a = @shape_owners[event.shape_a]
          b = @shape_owners[event.shape_b]
          next unless a && b

          ContactHitEvent.new(
            a: a,
            b: b,
            point: event.point,
            normal: event.normal,
            approach_speed: event.approach_speed
          )
        end
      end

      def build_sensor_events(type, raw_events)
        event_class = type == :sensor_begin ? SensorBeginEvent : SensorEndEvent
        raw_events.filter_map do |event|
          sensor = @shape_owners[event.sensor]
          visitor = @shape_owners[event.visitor]
          next unless sensor && visitor

          event_class.new(sensor: sensor, visitor: visitor)
        end
      end

      def dispatch_contact_events(type, events)
        events.each do |event|
          break unless @world&.valid?
          next if event.a.destroyed? || event.b.destroyed?

          @listeners[type].dup.each { |listener| listener.call(event) }
          next if event.a.destroyed? || event.b.destroyed?

          notify_collider_callbacks(event.a, type, event.b)
          next if event.a.destroyed? || event.b.destroyed?

          notify_collider_callbacks(event.b, type, event.a)
        end
      end

      def dispatch_hit_events(events)
        events.each do |event|
          break unless @world&.valid?
          next if event.a.destroyed? || event.b.destroyed?

          @listeners[:contact_hit].dup.each { |listener| listener.call(event) }
          next if event.a.destroyed? || event.b.destroyed?

          kwargs = { point: event.point, normal: event.normal, approach_speed: event.approach_speed }
          notify_collider_callbacks(event.a, :contact_hit, event.b, **kwargs)
          next if event.a.destroyed? || event.b.destroyed?

          notify_collider_callbacks(event.b, :contact_hit, event.a, **kwargs)
        end
      end

      def dispatch_sensor_events(type, events)
        events.each do |event|
          break unless @world&.valid?
          next if event.sensor.destroyed? || event.visitor.destroyed?

          @listeners[type].dup.each { |listener| listener.call(event) }
          next if event.sensor.destroyed? || event.visitor.destroyed?

          notify_collider_callbacks(event.sensor, type, event.visitor)
          next if event.sensor.destroyed? || event.visitor.destroyed?

          notify_collider_callbacks(event.visitor, type, event.sensor)
        end
      end

      def notify_collider_callbacks(collider, type, *args, **kwargs)
        return if collider.nil? || collider.destroyed?

        collider._callbacks_for(type).dup.each do |callback|
          break if collider.destroyed?

          if kwargs.empty?
            callback.call(*args)
          else
            callback.call(*args, **kwargs)
          end
        end
      end
    end
  end
end

require_relative "physics/components/collider"
require_relative "physics/components/rigidbody"
require_relative "physics/components/sphere_collider"
require_relative "physics/components/cube_collider"
require_relative "physics/components/capsule_collider"
