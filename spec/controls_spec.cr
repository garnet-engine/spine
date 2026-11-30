require "./spine_spec"

private def variant_asset
  spine_asset(<<-JSON)
    {"skeleton":{"spine":"4.2.22"},"bones":[{"name":"root"},{"name":"hand","parent":"root","x":10}],
    "slots":[{"name":"image","bone":"hand","attachment":"tile"}],
    "skins":[{"name":"default","attachments":{"image":{"tile":{"width":8,"height":8}}}},
             {"name":"wide","attachments":{"image":{"tile":{"width":16,"height":8}}}}],
    "animations":{"idle":{}}}
    JSON
end

it "discovers animations and skins and changes appearance independently per instance" do
  asset = variant_asset
  asset.animations.map(&.name).should eq(["idle"])
  asset.animations.first.duration.should eq(0_f32)
  asset.skins.should eq(["default", "wide"])
  a, b = asset.instantiate, asset.instantiate
  a.skin = "wide"
  positions = spine_draw(a.snapshot).mesh.positions.to_a.each_slice(2).map(&.first).to_a
  (positions.max - positions.min).should be_close(16_f32, 0.001_f32)
  original = spine_draw(b.snapshot).mesh.positions.to_a.each_slice(2).map(&.first).to_a
  (original.max - original.min).should be_close(8_f32, 0.001_f32)
  a.attachment("image", nil)
  a.snapshot.drawing.should be_empty
  a.attachment("image", "tile")
  a.snapshot.drawing.should_not be_empty
  expect_raises(SP::Error, "skin") { a.skin = "missing" }
  expect_raises(SP::Error, "attachment") { a.attachment("image", "missing") }
  a.snapshot.drawing.should_not be_empty
  a.close; b.close; asset.close
end

it "applies procedural bone edits after animation and preserves copied events during teardown" do
  asset = spine_asset
  instance = asset.instantiate
  instance.play("move", loop: false)
  events = instance.advance(0.5_f32) do |skeleton|
    expect_raises(SP::Error, "evaluated") { skeleton.snapshot }
    skeleton.bone_transform("hand").x.should be_close(20_f32, 0.001_f32)
    skeleton.set_bone("hand", x: 40_f32, scale_x: -1_f32, shear_y: 20_f32)
    expect_raises(SP::Error, "advance") { skeleton.advance(0_f32) }
  end
  instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(40_f32, 0.001_f32)
  events.any? { |event| event.name == "step" }.should be_true
  expect_raises(ArgumentError) { instance.set_bone("hand", x: Float32::NAN) }
  expect_raises(SP::Error, "bone") { instance.set_bone("missing", x: 1_f32) }
  instance.advance(0_f32) { |skeleton| skeleton.close; asset.close }
  expect_raises(SP::Error, "closed") { instance.snapshot }
end

it "loads an authored Spine 4.2 binary skeleton with the same pose contract" do
  bytes = IO::Memory.new
  bytes.write(Bytes.new(8, 0_u8)) # binary hash
  version = "4.2.22"
  bytes.write_byte((version.bytesize + 1).to_u8)
  bytes << version
  [0_f32, 0_f32, 0_f32, 0_f32, 100_f32].each { |value| bytes.write_bytes(value, IO::ByteFormat::BigEndian) }
  bytes.write(Bytes[0, 0, 1, 5]) # nonessential=false, strings=0, bones=1, name length=5
  bytes << "root"
  [0_f32, 3_f32, 4_f32, 1_f32, 1_f32, 0_f32, 0_f32, 0_f32].each { |value| bytes.write_bytes(value, IO::ByteFormat::BigEndian) }
  bytes.write(Bytes.new(11, 0_u8)) # inherit, skin-required, and nine empty section counts
  asset = SP::Asset.new(bytes.to_slice, File.read("#{__DIR__}/fixtures/rig.atlas")) do |_page|
    SG::Texture.new(SG::Image.new(8, 8, Bytes.new(256, 255_u8)))
  end
  instance = asset.instantiate
  instance.snapshot.bone("root").transform(0_f32, 0_f32)[0].should be_close(3_f32, 0.001_f32)
  instance.snapshot.bone("root").transform(0_f32, 0_f32)[1].should be_close(4_f32, 0.001_f32)
  instance.snapshot.drawing.should be_empty
  instance.close; asset.close

  loaded = SP::Asset.load(Garnet::Content::MemorySource.new(bytes.to_slice),
    Garnet::Content::MemorySource.new(File.read("#{__DIR__}/fixtures/rig.atlas").to_slice)) do |_page|
    SG::Texture.new(SG::Image.new(8, 8, Bytes.new(256, 255_u8)))
  end
  loaded.instantiate.tap(&.close)
  loaded.close
end

it "rejects binary version failures and NUL-terminated name aliases" do
  atlas = File.read("#{__DIR__}/fixtures/rig.atlas")
  wrong_version = Bytes.new(47, 0_u8)
  wrong_version[8] = 7_u8
  wrong_version[9, 6].copy_from("4.1.22".to_slice)
  expect_raises(SP::Error, "4.2") { SP::Asset.new(wrong_version, atlas) { |_page| raise "Unexpected texture resolution" } }
  expect_raises(SP::Error, "Truncated") { SP::Asset.new(Bytes.new(8, 0_u8), atlas) { |_page| raise "Unexpected texture resolution" } }
  asset = spine_asset
  instance = asset.instantiate
  expect_raises(SP::Error, "NUL") { instance.play("move\0suffix") }
  expect_raises(SP::Error, "NUL") { instance.mix("move\0suffix", "idle", 0.1_f32) }
  instance.close; asset.close
end
