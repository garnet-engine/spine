module Garnet::Spine
  record BoneTransform, x : Float32, y : Float32, rotation : Float32,
    scale_x : Float32, scale_y : Float32, shear_x : Float32, shear_y : Float32

  struct Event
    getter name : String, time : Float32, int_value : Int32, float_value : Float32, string_value : String

    def initialize(@name, @time, @int_value, @float_value, @string_value)
    end
  end

  class Pose
    getter drawing : G::Drawing
    @bones : Hash(String, Math::Mat4)
    @slots : Hash(String, String)

    def initialize(@drawing, bones : Hash(String, Math::Mat4), slots : Hash(String, String))
      @bones, @slots = bones.dup, slots.dup
    end

    # Matrices are skeleton-local and keep Spine's Y-up convention. Apply a
    # container Y reflection once when using Garnet's usual Y-down drawings.
    def bone(name : String) : Math::Mat4
      @bones[name]? || raise Error.new("Unknown bone #{name}")
    end

    # A slot's origin/orientation is its bone's frame, not its attachment's quad.
    def slot(name : String) : Math::Mat4
      bone(@slots[name]? || raise Error.new("Unknown slot #{name}"))
    end
  end

  class Instance
    @handle = Pointer(Void).null
    @meshes = [] of G::Mesh
    @advancing = false

    @owner : Thread = Thread.current

    def initialize(@asset : Asset)
      @handle = @asset.acquire
    end

    private def handle
      raise Error.new("Spine instance is closed") if @handle.null?
      @handle
    end

    # Reports whether `#advance` is currently a no-op. Instances start unpaused.
    getter? paused = false

    # Starts animation *name* on *track*. Plays once unless *loop* is true,
    # matching the other Garnet animation players. With *queue*, it starts
    # after the current entry, *delay* after its start.
    def play(name : String, loop : Bool = false, track : Int32 = 0, queue : Bool = false,
             delay : Time::Span = Time::Span.zero) : Nil
      play_seconds(name, loop, track, queue, delay.total_seconds.to_f32)
    end

    @[Deprecated("Pass `delay` as a `Time::Span`.")]
    def play(name : String, loop : Bool, track : Int32, queue : Bool, delay : Float32) : Nil
      play_seconds(name, loop, track, queue, delay)
    end

    @[Deprecated("Pass `delay` as a `Time::Span`.")]
    def play(name : String, *, delay : Float32, loop : Bool = false, track : Int32 = 0, queue : Bool = false) : Nil
      play_seconds(name, loop, track, queue, delay)
    end

    private def play_seconds(name : String, loop : Bool, track : Int32, queue : Bool, delay : Float32) : Nil
      raise ArgumentError.new("Invalid track or delay") unless track >= 0 && delay.finite?
      valid_name(name)
      raise Error.new("Unknown animation #{name}") unless GarnetSpine.play(handle, name, track, loop, queue, delay)
    end

    # Crossfades from animation *from* to *to* over *duration* whenever *to* replaces *from*.
    def mix(from : String, to : String, duration : Time::Span) : Nil
      mix_seconds(from, to, duration.total_seconds.to_f32)
    end

    @[Deprecated("Pass the mix duration as a `Time::Span`.")]
    def mix(from : String, to : String, seconds : Float32) : Nil
      mix_seconds(from, to, seconds)
    end

    private def mix_seconds(from : String, to : String, seconds : Float32) : Nil
      raise ArgumentError.new("Invalid mix duration") unless seconds.finite? && seconds >= 0
      valid_name(from)
      valid_name(to)
      raise Error.new("Unknown animation in mix") unless GarnetSpine.mix(handle, from, to, seconds)
    end

    # Holds the playhead: `#advance` returns no events until `#resume`.
    def pause : Nil
      @paused = true
    end

    # Lets `#advance` move the playhead again.
    def resume : Nil
      @paused = false
    end

    # Moves the current entry on *track* to *time* and evaluates the pose.
    # Timeline events between the old and new times are not reported.
    # Raises `Error` when nothing is playing on *track*.
    def seek(time : Time::Span, track : Int32 = 0) : Nil
      raise ArgumentError.new("Seek time and track must be nonnegative") if time < Time::Span.zero || track < 0
      raise Error.new("Cannot seek a Spine instance while advancing") if @advancing
      native = handle
      raise Error.new("No animation on track #{track}") unless GarnetSpine.seek(native, track, time.total_seconds.to_f32)
      GarnetSpine.evaluate(native, false)
    end

    # Returns the playhead of the current entry on *track*, or `nil` when the track is empty.
    def time(track : Int32 = 0) : Time::Span?
      seconds = GarnetSpine.track_time(handle, track)
      seconds.seconds if seconds >= 0
    end

    def reset
      GarnetSpine.clear(handle)
    end

    private def valid_name(name : String)
      raise Error.new("Embedded NUL in Spine name") if name.includes?('\0')
    end

    def skin=(name : String)
      valid_name(name)
      raise Error.new("Unknown skin #{name}") unless GarnetSpine.skin(handle, name)
      evaluate_pose unless @advancing
    end

    def attachment(slot : String, name : String?)
      valid_name(slot)
      valid_name(name) if name
      raise Error.new("Unknown slot or attachment #{slot}/#{name}") unless GarnetSpine.attachment(handle, slot, name ? name.to_unsafe : Pointer(UInt8).null)
      evaluate_pose unless @advancing
    end

    def bone_transform(name : String) : BoneTransform
      valid_name(name)
      values = StaticArray(Float32, 7).new(0_f32)
      raise Error.new("Unknown bone #{name}") unless GarnetSpine.bone_local(handle, name, values.to_unsafe, false)
      BoneTransform.new(values[0], values[1], values[2], values[3], values[4], values[5], values[6])
    end

    def set_bone(name : String, x : Float32? = nil, y : Float32? = nil, rotation : Float32? = nil,
                 scale_x : Float32? = nil, scale_y : Float32? = nil, shear_x : Float32? = nil, shear_y : Float32? = nil)
      before = bone_transform(name)
      values = StaticArray[x || before.x, y || before.y, rotation || before.rotation,
        scale_x || before.scale_x, scale_y || before.scale_y, shear_x || before.shear_x, shear_y || before.shear_y]
      raise ArgumentError.new("Bone transform must be finite") unless values.all?(&.finite?)
      GarnetSpine.bone_local(handle, name, values.to_unsafe, true)
      evaluate_pose unless @advancing
    end

    def evaluate_pose
      GarnetSpine.evaluate(handle, false)
    end

    # Advances the playhead by *delta* and returns the timeline events crossed.
    #
    # No foreign callbacks enter game code. Named timeline events are copied
    # synchronously and returned to the caller, who chooses when to dispatch.
    # Returns no events and leaves the pose unchanged while `#paused?`.
    def advance(delta : Time::Span) : Array(Event)
      advance_seconds(delta.total_seconds.to_f32) { |_instance| }
    end

    # Advances like `#advance`, yielding before the pose is evaluated so the
    # block can apply procedural bone edits.
    def advance(delta : Time::Span, &block : Instance ->) : Array(Event)
      advance_seconds(delta.total_seconds.to_f32, &block)
    end

    @[Deprecated("Pass the delta as a `Time::Span`.")]
    def advance(seconds : Float32) : Array(Event)
      advance_seconds(seconds) { |_instance| }
    end

    @[Deprecated("Pass the delta as a `Time::Span`.")]
    def advance(seconds : Float32, &block : Instance ->) : Array(Event)
      advance_seconds(seconds, &block)
    end

    private def advance_seconds(seconds : Float32, &block : Instance ->) : Array(Event)
      raise ArgumentError.new("Delta must be finite and nonnegative") unless seconds.finite? && seconds >= 0
      raise Error.new("Cannot recursively advance a Spine instance") if @advancing
      return [] of Event if paused?
      native = handle
      @advancing = true
      begin
        GarnetSpine.advance(native, seconds)
        events = Array(Event).new(GarnetSpine.event_count(native)) do |index|
          Event.new(String.new(GarnetSpine.event_name(native, index)), GarnetSpine.event_time(native, index),
            GarnetSpine.event_int(native, index), GarnetSpine.event_float(native, index), String.new(GarnetSpine.event_text(native, index)))
        end
        begin
          block.call(self)
        ensure
          GarnetSpine.evaluate(@handle, true) unless @handle.null?
        end
        events
      ensure
        @advancing = false
      end
    end

    def snapshot : Pose
      raise Error.new("Pose has not been evaluated during advance callback") if @advancing
      native = handle
      operations = [] of G::DrawingOp
      meshes = [] of G::Mesh
      command = GarnetSpine.render(native)
      until command.null?
        count, length = GarnetSpine.vertices(command), GarnetSpine.index_count(command)
        if count > 0 && length > 0
          colors = Slice.new(GarnetSpine.colors(command), count)
          dark = Slice.new(GarnetSpine.dark_colors(command), count)
          light_colors = colors.map { |value| (value << 8) | (value >> 24) }
          dark_colors = dark.map { |value| (value << 8) | 255_u32 }
          positions = Slice.new(GarnetSpine.positions(command), count*2).to_a
          uv = Slice.new(GarnetSpine.uvs(command), count*2).to_a
          indices = Slice.new(GarnetSpine.indices(command), length).map(&.to_u32)
          previous = @meshes[meshes.size]?
          uv_stream = previous && previous.uvs.to_a == uv ? previous.uvs : G::Stream(Float32).new(uv)
          index_stream = previous && previous.indices.to_a == indices ? previous.indices : G::Stream(UInt32).new(indices)
          previous_tint = previous.try(&.vertex_tint)
          tint = if previous_tint && previous_tint.light.to_a == light_colors && previous_tint.dark.try(&.to_a) == dark_colors
                   previous_tint
                 else
                   G::VertexTint.new(light_colors, dark_colors)
                 end
          mesh = G::Mesh.new(G::Stream(Float32).new(positions), uv_stream, index_stream, tint)
          meshes << mesh
          page = GarnetSpine.page(command)
          material = G::Material.new(G::TextureRegion.new(@asset.texture(page)), @asset.sampler(page))
          blend = case GarnetSpine.blend(command)
                  when 0 then G::DirectBlend::SourceOver
                  when 1 then G::DirectBlend::Additive
                  when 2 then G::DirectBlend::Multiply
                  when 3 then G::DirectBlend::Screen
                  else        raise Error.new("Unknown Spine blend mode")
                  end
          operations << G::PrimitiveOp.new(G::MeshPrimitive.new(G::Draw.new(mesh, material, blend: blend)))
        end
        command = GarnetSpine.next_command(command)
      end
      @meshes = meshes
      bones = {} of String => Math::Mat4
      values = StaticArray(Float32, 6).new(0_f32)
      GarnetSpine.bone_count(native).times do |index|
        GarnetSpine.bone_matrix(native, index, values.to_unsafe)
        matrix = Math::Mat4.identity
        matrix[0, 0], matrix[0, 1], matrix[1, 0], matrix[1, 1], matrix[0, 3], matrix[1, 3] =
          values[0], values[1], values[2], values[3], values[4], values[5]
        bones[String.new(GarnetSpine.bone_name(native, index))] = matrix
      end
      slots = {} of String => String
      GarnetSpine.slot_count(native).times do |index|
        slots[String.new(GarnetSpine.slot_name(native, index))] = String.new(GarnetSpine.slot_bone(native, index))
      end
      Pose.new(G::Drawing.new(operations), bones, slots)
    end

    def closed? : Bool
      @handle.null?
    end

    # Frees the native skeleton and its animation state. Call it on the
    # owner thread (usually from an ECS `on_remove` observer). Repeated calls
    # have no effect.
    def close
      unless @handle.null?
        GarnetSpine.instance_free(@handle)
        @handle = Pointer(Void).null
        @asset.release
      end
    end

    # Garbage-collection backstop: spine-cpp isn't thread-safe and finalizers
    # run on whichever thread allocates next, so the free is queued on the
    # owner thread's `Garnet::ReleaseQueue` instead of running here.
    def finalize
      handle = @handle
      return if handle.null?
      @handle = Pointer(Void).null
      asset = @asset
      Garnet::ReleaseQueue.for(@owner).enqueue do
        GarnetSpine.instance_free(handle)
        asset.release
      end
    end
  end
end
