require "spec"
require "../src/garnet-spine"

private def playback_asset
  Garnet::Spine::Asset.new(File.read("#{__DIR__}/fixtures/rig.json"), File.read("#{__DIR__}/fixtures/rig.atlas")) do |_page|
    Garnet::Graphics::Texture.new(Garnet::Graphics::Image.new(8, 8, Bytes.new(8*8*4, 255_u8)))
  end
end

private def hand_x(instance) : Float32
  instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0]
end

describe Garnet::Spine::Instance do
  it "advances with Time::Span, seeks without events and pauses consistently" do
    asset = playback_asset
    instance = asset.instantiate
    begin
      instance.paused?.should be_false
      expect_raises(Garnet::Spine::Error, "track") { instance.seek(0.seconds) }
      instance.time.should be_nil
      instance.play("move")
      instance.advance(0.5.seconds).map(&.name).should eq(["step"])
      hand_x(instance).should be_close(20_f32, 0.01_f32)

      instance.seek(100.milliseconds)
      instance.time.not_nil!.total_seconds.should be_close(0.1, 1e-4)
      hand_x(instance).should be_close(12_f32, 0.01_f32)
      instance.advance(100.milliseconds).should be_empty
      instance.advance(100.milliseconds).map(&.name).should eq(["step"])

      instance.pause
      instance.paused?.should be_true
      instance.advance(1.second).should be_empty
      instance.time.not_nil!.total_seconds.should be_close(0.3, 1e-4)
      instance.resume

      # Plays once by default: the pose holds at the last frame.
      instance.advance(2.seconds)
      hand_x(instance).should be_close(30_f32, 0.01_f32)
      instance.play("move", loop: true)
      instance.advance(1.5.seconds)
      hand_x(instance).should be_close(20_f32, 0.01_f32)
    ensure
      instance.close
      asset.close
    end
  end

  it "accepts Time::Span mix and queue delays" do
    asset = playback_asset
    instance = asset.instantiate
    begin
      instance.mix("move", "idle", 500.milliseconds)
      instance.play("idle")
      instance.play("move", queue: true, delay: 250.milliseconds)
      instance.advance(750.milliseconds)
      instance.advance(0.seconds)
      hand_x(instance).should be_close(20_f32, 0.01_f32)
    ensure
      instance.close
      asset.close
    end
  end
end
