require "spec"
require "../src/garnet-spine"

alias SP = Garnet::Spine
alias SG = Garnet::Graphics

def spine_asset(json = File.read("#{__DIR__}/fixtures/rig.json"), atlas = File.read("#{__DIR__}/fixtures/rig.atlas"))
  SP::Asset.new(json, atlas) do |page|
    page.name.should eq("page.png")
    SG::Texture.new(SG::Image.new(8, 8, Bytes.new(8*8*4, 255_u8)))
  end
end

def spine_draw(pose)
  draws = [] of SG::Draw
  pose.drawing[0].as(SG::PrimitiveOp).primitive.each_draw { |draw| draws << draw }
  draws.first
end

describe SP do
  it "shares setup data while retaining independent animated snapshots" do
    asset = spine_asset
    a, b = asset.instantiate, asset.instantiate
    before = a.snapshot
    spine_draw(before).mesh.positions.to_a.min.should be_close(6_f32, 0.001_f32)
    a.play("move", loop: false)
    a.advance(0.5_f32)
    after = a.snapshot
    after.bone("hand").transform(0_f32, 0_f32)[0].should be_close(20_f32, 0.001_f32)
    after.bone("hand").transform(0_f32, 0_f32)[1].should be_close(20_f32, 0.001_f32)
    b.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(10_f32, 0.001_f32)
    spine_draw(before).mesh.positions.to_a.should_not eq(spine_draw(after).mesh.positions.to_a)
    spine_draw(before).mesh.uvs.should be(spine_draw(after).mesh.uvs)
    expect_raises(SP::Error, "instances") { asset.close }
    a.close; a.close; b.close; asset.close; asset.close
    spine_draw(after).mesh.positions.size.should eq(8)
    expect_raises(SP::Error, "closed") { a.advance(0_f32) }
    expect_raises(SP::Error, "closed") { asset.instantiate }
  end

  it "copies animation events before native state can dispose them" do
    asset = spine_asset
    instance = asset.instantiate
    instance.play("move", loop: false)
    events = instance.advance(0.5_f32)
    event = events.find { |e| e.name == "step" }.not_nil!
    instance.play("idle")
    instance.close; asset.close
    event.int_value.should eq(7)
    event.string_value.should eq("foot")
    event.time.should eq(0.25_f32)
  end

  it "returns an empty string for an event without a string payload" do
    json = File.read("#{__DIR__}/fixtures/rig.json").sub(
      "\"int\":7,\"string\":\"foot\"", "\"int\":7")
    asset = spine_asset(json)
    instance = asset.instantiate
    instance.play("move", loop: false)
    instance.advance(0.5_f32).find { |event| event.name == "step" }.not_nil!.string_value.should eq("")
    instance.close; asset.close
  end

  it "resolves multiple atlas pages without conflating their texture resources" do
    atlas = File.read("#{__DIR__}/fixtures/rig.atlas") + "\nsecond.png\nsize: 8, 8\nfilter: Nearest, Nearest\npma: false\ntile2\nbounds: 0, 0, 8, 8\n"
    json = <<-JSON
      {"skeleton":{"spine":"4.2.22"},"bones":[{"name":"root"}],
      "slots":[{"name":"a","bone":"root","attachment":"tile"},{"name":"b","bone":"root","attachment":"tile2"}],
      "skins":[{"name":"default","attachments":{"a":{"tile":{"width":8,"height":8}},"b":{"tile2":{"width":8,"height":8}}}}],"animations":{}}
      JSON
    names = [] of String
    asset = SP::Asset.new(json, atlas) do |page|
      names << page.name
      SG::Texture.new(SG::Image.new(8, 8, Bytes.new(256, 255_u8)))
    end
    instance = asset.instantiate
    pose = instance.snapshot
    names.should eq(["page.png", "second.png"])
    draws = [] of SG::Draw
    pose.drawing.each { |op| op.as(SG::PrimitiveOp).primitive.each_draw { |draw| draws << draw } }
    draws.size.should eq(2)
    draws[0].material.region.texture.resource.should_not be(draws[1].material.region.texture.resource)
    instance.close; asset.close
  end

  it "rejects mismatched exports and invalid animation requests" do
    expect_raises(SP::Error, "4.2") { spine_asset(File.read("#{__DIR__}/fixtures/rig.json").sub("4.2.22", "4.1.00")) }
    asset = spine_asset
    instance = asset.instantiate
    expect_raises(SP::Error, "animation") { instance.play("missing") }
    expect_raises(ArgumentError) { instance.advance(-1_f32) }
    expect_raises(ArgumentError) { instance.advance(Float32::NAN) }
    instance.close; asset.close
  end

  it "reports missing atlas regions and page metadata mismatches" do
    json, atlas = File.read("#{__DIR__}/fixtures/rig.json"), File.read("#{__DIR__}/fixtures/rig.atlas")
    expect_raises(SP::Error, "Error reading attachment") { spine_asset(json.sub("\"tile\":{", "\"tile\":{\"path\":\"missing\","), atlas) }
    expect_raises(SP::Error, "alpha mode") { spine_asset(json, atlas.sub("pma: false", "pma: true")) }
    expect_raises(SP::Error, "dimensions") { spine_asset(json, atlas.sub("size: 8, 8", "size: 16, 8")) }
    expect_raises(SP::Error, "filtering") { spine_asset(json, atlas.sub("Nearest, Nearest", "MipMap, Linear")) }
  end

  it "evaluates weighted meshes and deforms without mutating previous geometry" do
    asset = spine_asset(File.read("#{__DIR__}/fixtures/mesh.json"))
    instance = asset.instantiate
    before = instance.snapshot
    spine_draw(before).mesh.positions.to_a.zip([6, 16, 14, 16, 14, 24, 6, 24]).each do |actual, expected|
      actual.should be_close(expected, 0.001_f32)
    end
    instance.play("bend", loop: false)
    instance.advance(0.5_f32)
    after = instance.snapshot
    spine_draw(after).mesh.positions[0].should be_close(8_f32, 0.001_f32)
    spine_draw(before).mesh.positions[0].should be_close(6_f32, 0.001_f32)
    instance.close; asset.close
  end

  it "clips triangles in skeleton space and preserves the clip end slot" do
    asset = spine_asset(File.read("#{__DIR__}/fixtures/clipped.json"))
    instance = asset.instantiate
    mesh = spine_draw(instance.snapshot).mesh
    xs, ys = [] of Float32, [] of Float32
    mesh.positions.to_a.each_slice(2) { |p| xs << p[0]; ys << p[1] }
    xs.min.should be_close(10_f32, 0.001_f32)
    xs.max.should be_close(14_f32, 0.001_f32)
    ys.min.should be_close(16_f32, 0.001_f32)
    ys.max.should be_close(24_f32, 0.001_f32)
    instance.close; asset.close
  end

  it "keeps rotated atlas UVs and retains two-color vertex tint" do
    json, atlas = File.read("#{__DIR__}/fixtures/rig.json"), File.read("#{__DIR__}/fixtures/rig.atlas")
    a, b = spine_asset(json, atlas), spine_asset(json, atlas + "rotate: 90\n")
    i, j = a.instantiate, b.instantiate
    spine_draw(i.snapshot).mesh.uvs.to_a.should_not eq(spine_draw(j.snapshot).mesh.uvs.to_a)
    i.close; j.close; a.close; b.close
    asset = spine_asset(json.sub("\"attachment\":\"tile\"", "\"attachment\":\"tile\",\"dark\":\"ff0000\""))
    instance = asset.instantiate
    spine_draw(instance.snapshot).mesh.vertex_tint.not_nil!.dark.not_nil!.to_a.uniq.should eq([0xff0000ff_u32])
    instance.close; asset.close
  end

  it "mixes and queues named animations and can reset to the setup pose" do
    asset = spine_asset
    instance = asset.instantiate
    instance.mix("move", "idle", 0.5_f32)
    instance.play("move", loop: false)
    instance.advance(1_f32)
    instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(30_f32, 0.001_f32)
    instance.play("idle")
    instance.advance(0.25_f32)
    instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(20_f32, 0.01_f32)
    instance.reset
    instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(10_f32, 0.001_f32)
    instance.play("idle", loop: false)
    instance.play("move", queue: true, delay: 0.25_f32)
    instance.advance(0.75_f32)
    instance.advance(0_f32)
    instance.snapshot.bone("hand").transform(0_f32, 0_f32)[0].should be_close(20_f32, 0.01_f32)
    instance.close; asset.close
  end
end

it "loads JSON skeletons and atlases from content sources" do
  json = Garnet::Content::MemorySource.new(File.read("#{__DIR__}/fixtures/rig.json").to_slice)
  atlas = Garnet::Content::MemorySource.new(File.read("#{__DIR__}/fixtures/rig.atlas").to_slice)
  pages = [] of String
  asset = SP::Asset.load(json, atlas) do |page|
    pages << page.name
    SG::Texture.new(SG::Image.new(8, 8, Bytes.new(8*8*4, 255_u8)))
  end
  pages.should eq(["page.png"])
  asset.animations.should_not be_empty
  asset.close
end

it "roots spine errors in Garnet::Error" do
  SP::Error.new.should be_a(Garnet::Error)
end
