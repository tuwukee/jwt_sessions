# frozen_string_literal: true

require "minitest/autorun"

# The examples of the README are valid Ruby and its internal links point to existing sections
class TestReadme < Minitest::Test
  README = File.read(File.expand_path("../../README.md", __dir__))

  def test_ruby_examples_are_valid
    ruby_blocks.each do |line, code|
      next if code.match?(/^(>|=>) /) # an irb session

      # a standalone "..." stands for omitted code
      code = code.gsub(/(?<![\w"'.])\.\.\.(?![\w"'.])/, "nil")
      begin
        RubyVM::InstructionSequence.compile(code)
      rescue SyntaxError => e
        flunk "README.md:#{line}: #{e.message.lines.first}"
      end
    end
  end

  def test_internal_links_point_to_sections
    anchors = README.scan(/^#+ (.+)$/).flatten.map { |heading| anchor(heading) }

    README.scan(/\]\(#([^)]+)\)/).flatten.uniq.each do |link|
      assert_includes anchors, link, "README.md links to a missing section: ##{link}"
    end
  end

  private

  # [line number, code] of each ```ruby block
  def ruby_blocks
    README.to_enum(:scan, /^```ruby\n(.*?)^```/m).map do
      [README[0...Regexp.last_match.begin(0)].count("\n") + 1, Regexp.last_match[1]]
    end
  end

  # the anchor GitHub generates for a heading
  def anchor(heading)
    heading.downcase.gsub(/[^\w\- ]/, "").tr(" ", "-")
  end
end
