module Garnet::Spine
  alias G = Graphics

  # Base class for errors raised by `garnet-spine`, such as native load
  # failures or use of a closed asset or instance.
  class Error < Garnet::Error
  end

  record AnimationInfo, name : String, duration : Float32

  struct Page
    getter name : String, width : Int32, height : Int32, sampler : G::Sampler
    getter? premultiplied : Bool

    def initialize(@name, @width, @height, @premultiplied, @sampler)
    end
  end

  # Native setup data is shared; instances retain this owner. Explicit close is
  # rejected while instances are live. All calls belong to one owner thread.
  class Asset
    @handle = Pointer(Void).null
    @instances = 0
    @owner : Thread = Thread.current
    @textures = [] of G::Texture
    @pages = [] of Page

    def initialize(data : String | Bytes, atlas : String, &resolve : Page -> G::Texture)
      raise Error.new("Embedded NUL in Spine atlas") if atlas.includes?('\0')
      version = if data.is_a?(String)
                  raise Error.new("Embedded NUL in Spine JSON") if data.includes?('\0')
                  JSON.parse(data)["skeleton"]?.try(&.["spine"]?).try(&.as_s?)
                else
                  binary_version(data)
                end
      raise Error.new("Spine export must match runtime 4.2") unless version && version.starts_with?("4.2.")
      error = Bytes.new(2048, 0_u8)
      @handle = data.is_a?(String) ? GarnetSpine.asset_new(data, atlas, error, error.size) : GarnetSpine.asset_new_binary(data, data.size, atlas, error, error.size)
      raise Error.new("Spine: #{String.new(error.to_unsafe)}") if @handle.null?
      begin
        GarnetSpine.page_count(@handle).times do |index|
          filter = GarnetSpine.page_filter(@handle, index)
          raise Error.new("Atlas requires unsupported wrap or mipmap filtering") if filter < 0
          page = Page.new(String.new(GarnetSpine.page_name(@handle, index)),
            GarnetSpine.page_width(@handle, index), GarnetSpine.page_height(@handle, index),
            GarnetSpine.page_pma(@handle, index), G::Sampler.new(filter == 0 ? G::Filter::Nearest : G::Filter::Linear))
          texture = resolve.call(page)
          unless texture.width == page.width && texture.height == page.height
            raise Error.new("Atlas page dimensions do not match texture: #{page.name}")
          end
          unless texture.resource.info.alpha_mode.premultiplied? == page.premultiplied?
            raise Error.new("Atlas page alpha mode does not match texture: #{page.name}")
          end
          @pages << page
          @textures << texture
        end
      rescue exception
        close
        raise exception
      end
    end

    # Loads a Spine 4.2 skeleton and its atlas from content sources.
    #
    # *skeleton* holds either a JSON export (detected by a leading `{`) or a
    # binary `.skel` export; *atlas* holds the atlas text. Both are read once.
    # The block resolves each atlas page to a texture, as with `.new`.
    #
    # ```
    # asset = Garnet::Spine::Asset.load(Garnet::Content::FileSource.new("hero.skel"),
    #   Garnet::Content::FileSource.new("hero.atlas")) { |page| textures.fetch(page.name) }
    # ```
    def self.load(skeleton : Garnet::Content::Source, atlas : Garnet::Content::Source, &resolve : Page -> G::Texture) : Asset
      bytes = skeleton.open(&.getb_to_end)
      atlas_text = atlas.open(&.gets_to_end)
      text = String.new(bytes)
      json = text.valid_encoding? && text.lstrip.starts_with?('{')
      json ? new(text, atlas_text, &resolve) : new(bytes, atlas_text, &resolve)
    end

    private def binary_version(data : Bytes) : String
      raise Error.new("Truncated Spine binary header") if data.size < 47
      index, length, shift = 8, 0, 0
      loop do
        raise Error.new("Invalid Spine binary version length") if index >= data.size || shift > 28
        byte = data[index]; index += 1
        length |= (byte & 127).to_i << shift
        break if byte < 128
        shift += 7
      end
      raise Error.new("Invalid Spine binary version") unless length > 1 && length <= 256 && index + length - 1 <= data.size
      String.new(data[index, length - 1])
    end

    private def handle
      raise Error.new("Spine asset is closed") if @handle.null?
      @handle
    end

    def animations : Array(AnimationInfo)
      native = handle
      Array(AnimationInfo).new(GarnetSpine.animation_count(native)) do |index|
        AnimationInfo.new(String.new(GarnetSpine.animation_name(native, index)), GarnetSpine.animation_duration(native, index))
      end
    end

    def skins : Array(String)
      native = handle
      Array(String).new(GarnetSpine.skin_count(native)) { |index| String.new(GarnetSpine.skin_name(native, index)) }
    end

    def instantiate : Instance
      Instance.new(self)
    end

    protected def acquire : Pointer(Void)
      raise Error.new("Spine asset is closed") if @handle.null?
      handle = GarnetSpine.instance_new(@handle)
      @instances += 1
      handle
    end

    protected def release
      @instances -= 1
    end

    protected def texture(index : Int32) : G::Texture
      @textures[index]
    end

    protected def sampler(index : Int32) : G::Sampler
      @pages[index].sampler
    end

    # Releases the native asset. Raises `Spine::Error` while instances are
    # still live; close those first. Repeated calls have no effect.
    def close
      raise Error.new("Spine asset still has live instances") if @instances > 0
      unless @handle.null?
        GarnetSpine.asset_free(@handle)
        @handle = Pointer(Void).null
      end
    end

    # Reports whether `#close` has run.
    def closed? : Bool
      @handle.null?
    end

    # Garbage-collection backstop: the free is queued on the owner thread's
    # `Garnet::ReleaseQueue` (see `Instance#finalize`).
    def finalize
      handle = @handle
      return if handle.null?
      @handle = Pointer(Void).null
      Garnet::ReleaseQueue.for(@owner).enqueue { GarnetSpine.asset_free(handle) }
    end
  end
end
