require "spec"
require "../src/garnet-text-harfbuzz"
require "harfbuzz/testing"

it "loads through a content source and publishes scaled ligature and Arabic runs" do
  source = Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS)
  font = Garnet::Text::HarfBuzzFont.new(source)
  run = font.shape("office", 24_f32)
  run.glyphs.size.should be < 6
  run.glyphs.any? { |g| g.byte_end - g.byte_start > 1 }.should be_true
  run.advance_x.should be > 20
  run.bounds.should_not be_nil
  font.metrics.ascender.should be > 0
  font.shape("", 24_f32).bounds.should be_nil
  font.shape("Aé", 24_f32).glyphs.last.byte_start.should eq(1)
  expect_raises(ArgumentError) { font.shape("line\nbreak", 24_f32) }
end

it "preserves RTL and combining-mark source ranges after font source readers close" do
  font = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::ARABIC))
  run = font.shape("سلام", 30_f32, direction: :rtl, script: "Arab", language: "ar")
  run.direction.rtl?.should be_true
  run.glyphs.first.byte_start.should be > run.glyphs.last.byte_start
  run.glyphs.all? { |g| g.byte_start.even? && g.byte_end.even? }.should be_true
  run.glyphs.all? { |g| g.id > 0 }.should be_true
  GC.collect
  run.bounds.should_not be_nil
  sans = Garnet::Text::HarfBuzzFont.new(Garnet::Content::FileSource.new(HarfBuzz::Testing::SANS))
  accent = sans.shape("x\u0301", 24_f32)
  accent.glyphs.map { |g| {g.byte_start, g.byte_end} }.uniq.should eq([{0, 3}])
end

it "loads fonts with the loader convention and registers a default importer" do
  bytes = File.read(HarfBuzz::Testing::SANS).to_slice
  font = Garnet::Text::HarfBuzzFont.load(Garnet::Content::MemorySource.new(bytes))
  font.supports?('o').should be_true
  importer = Garnet::Content::Importer.default?("font").should_not be_nil
  importer.extensions.should contain(".ttf")
end
