require "spec"
require "../src/garnet-spine"

private def finalizer_asset
  Garnet::Spine::Asset.new(File.read("#{__DIR__}/fixtures/rig.json"), File.read("#{__DIR__}/fixtures/rig.atlas")) do |_page|
    Garnet::Graphics::Texture.new(Garnet::Graphics::Image.new(8, 8, Bytes.new(8*8*4, 255_u8)))
  end
end

describe "Spine finalizers" do
  it "queue native frees on the owner thread instead of running them where the GC finalizes" do
    queue = Garnet::ReleaseQueue.current
    Thread.new { 3.times { GC.collect } }.join
    queue.drain
    released = queue.released
    make = ->{ 8.times { finalizer_asset.tap { |asset| 4.times { Garnet::Spine::Instance.new(asset) } } }; nil }
    make.call
    Thread.new { 3.times { GC.collect } }.join
    queue.released.should eq(released)
    queue.size.should be > 0
    # Instances drain first and keep their asset alive until they have run.
    3.times do
      Garnet::ReleaseQueue.drain_current
      Thread.new { 3.times { GC.collect } }.join
    end
    Garnet::ReleaseQueue.drain_current
    queue.released.should be > released
  end

  it "leaves nothing for the finalizer after an explicit close" do
    queue = Garnet::ReleaseQueue.current
    asset = finalizer_asset
    instance = Garnet::Spine::Instance.new(asset)
    instance.close
    asset.close
    queue.drain
    instance.finalize
    asset.finalize
    queue.size.should eq(0)
  end
end
