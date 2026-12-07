require "garnet-content"
require "garnet-text"
require "harfbuzz"

module Garnet::Text
  # Shapes a single script and direction run with HarfBuzz.
  #
  # Construct from a content source and a zero-based face index. Use
  # `garnet-text-layout` for paragraph wrapping and bidirectional ordering.
  class HarfBuzzFont < Font
    @font : ::HarfBuzz::Font
    @metrics : Metrics?
    @glyph_paths = {} of UInt32 => Vector::Path

    def initialize(source : Content::Source, face_index : UInt32 = 0)
      @font = source.open { |io| ::HarfBuzz::Font.new(io, face_index) }
    end

    # Loads face *face_index* of the font or font collection in *source*.
    #
    # Same as `.new`; the name follows the `X.load(source)` loader convention.
    #
    # ```
    # font = Garnet::Text::HarfBuzzFont.load(Garnet::Content::FileSource.new("NotoSans-Regular.ttf"))
    # ```
    def self.load(source : Content::Source, face_index : UInt32 = 0) : HarfBuzzFont
      new(source, face_index)
    end

    def metrics : Metrics
      @metrics ||= begin
        value = @font.metrics
        scale = 1_f32/@font.units_per_em
        Metrics.new(value.ascender*scale, -value.descender*scale, value.line_gap*scale)
      end
    end

    def supports?(char : Char) : Bool
      !@font.glyph(char).nil?
    end

    def script(char : Char) : String?
      ::HarfBuzz.script(char)
    end

    def glyph_path(id : UInt32) : Vector::Path
      @glyph_paths[id] ||= begin
        scale = 1.0/@font.units_per_em
        Vector::Path.build do |builder|
          @font.outline(id).each do |command|
            a, b, c = command.a, command.b, command.c
            case command.verb
            when .move?  then builder.move_to(a[0]*scale, -a[1]*scale)
            when .line?  then builder.line_to(a[0]*scale, -a[1]*scale)
            when .cubic? then builder.curve_to(a[0]*scale, -a[1]*scale, b[0]*scale, -b[1]*scale, c[0]*scale, -c[1]*scale)
            when .close? then builder.close
            end
          end
        end
      end
    end

    # Shapes one script/direction run. Paragraph bidi, fallback and line breaking
    # are orchestration above this API, never guessed from glyph indices.
    def shape(text : String, size : Float32, direction : Direction = Direction::LTR, script : String? = nil, language : String = "und", features : Enumerable(String) = [] of String) : GlyphRun
      raise ArgumentError.new("Font size must be finite within (0,4096]") unless size.finite? && 0 < size <= 4096
      raise ArgumentError.new("Shape a single run without line breaks or control characters") if text.each_char.any? { |char| char.ord < 32 || 0x7f <= char.ord < 0xa0 || char == '\u2028' || char == '\u2029' }
      native_direction = ::HarfBuzz::Direction.from_value(direction.value + 4)
      shaped = @font.shape(text, native_direction, script, language, features)
      boundaries = shaped.map(&.cluster.to_i32).sort.uniq
      boundaries << text.bytesize
      ends = {} of Int32 => Int32
      boundaries.each_cons(2) { |pair| ends[pair[0]] = pair[1] }
      scale = size.to_f64/@font.units_per_em
      x, y = 0.0, 0.0
      glyphs = shaped.map do |glyph|
        first = glyph.cluster.to_i32
        last = ends[first]? || raise ::HarfBuzz::Error.new("Invalid glyph cluster")
        value = Glyph.new(glyph.id, first, last,
          (x + glyph.x_offset*scale).to_f32, (y - glyph.y_offset*scale).to_f32,
          (glyph.x_advance*scale).to_f32, (-glyph.y_advance*scale).to_f32)
        x += glyph.x_advance*scale
        y -= glyph.y_advance*scale
        value
      end
      GlyphRun.new(self, text, size, glyphs, direction)
    end
  end
end

Garnet::Content::Importer.register(
  Garnet::Content::Importer.loader("font", [".ttf", ".otf", ".ttc", ".otc"], Garnet::Text::HarfBuzzFont))
