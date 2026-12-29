# frozen_string_literal: true

require_relative "test_helper"
require "minitest/mock"
require "tmpdir"
require "fileutils"
require "digest"

class LensCorpusTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir("lens-corpus-test-")
    @a = write("a.md", "# A\n\nAlpha.\n")
    @b = write("b.txt", "Bravo without trailing newline")
    @dir = File.join(@tmp, "patterns")
    FileUtils.mkdir_p(@dir)
    @d2 = write("patterns/02-second.md", "second\n")
    @d1 = write("patterns/01-first.markdown", "first\n")
    write("patterns/ignored.rb", "puts 1\n")
    FileUtils.mkdir_p(File.join(@dir, "nested"))
    write("patterns/nested/deep.md", "deep\n")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def write(rel, content)
    path = File.join(@tmp, rel)
    File.write(path, content)
    path
  end

  def with_default_external(encoding)
    original = Encoding.default_external
    verbose, $VERBOSE = $VERBOSE, nil
    Encoding.default_external = encoding
    yield
  ensure
    Encoding.default_external = original
    $VERBOSE = verbose
  end

  def test_single_file_is_byte_for_byte_and_unmarked
    result = Lens::Corpus.gather([@b])

    assert_equal File.read(@b), result[:text]
    assert_equal 1, result[:files].size
    assert_equal "b.txt", result[:files].first.basename
    assert_equal Digest::SHA256.file(@b).hexdigest, result[:files].first.sha256
  end

  def test_multiple_files_get_boundary_markers_in_given_order
    result = Lens::Corpus.gather([@b, @a])

    expected = "<!-- source file 1 of 2: b.txt -->\nBravo without trailing newline\n\n" \
               "<!-- source file 2 of 2: a.md -->\n# A\n\nAlpha.\n"
    assert_equal expected, result[:text]
    assert_equal %w[b.txt a.md], result[:files].map(&:basename)
  end

  def test_per_file_sha256_and_bytes
    result = Lens::Corpus.gather([@a, @b])
    a, b = result[:files]

    assert_equal Digest::SHA256.file(@a).hexdigest, a.sha256
    assert_equal File.size(@a), a.bytes
    assert_equal Digest::SHA256.file(@b).hexdigest, b.sha256
    refute_equal a.sha256, b.sha256
  end

  def test_directory_expands_to_sorted_corpus_files_non_recursively
    result = Lens::Corpus.gather([@dir])

    assert_equal %w[01-first.markdown 02-second.md], result[:files].map(&:basename)
    assert_includes result[:text], "<!-- source file 1 of 2: 01-first.markdown -->"
    refute_includes result[:text], "deep"
    refute_includes result[:text], "puts 1"
  end

  def test_mixed_directory_and_file_and_duplicates_collapse
    result = Lens::Corpus.gather([@a, @dir, @a])

    assert_equal %w[a.md 01-first.markdown 02-second.md], result[:files].map(&:basename)
  end

  # Encoding.default_external is US-ASCII when LANG is unset; the prompt
  # template has em-dashes, so a corpus tagged US-ASCII cannot be spliced in.
  def test_utf8_corpus_reaches_the_prompt_under_an_ascii_locale
    one = write("one.md", "Small objects — always.\n")
    two = write("two.md", "Café rules.\n")

    with_default_external(Encoding::US_ASCII) do
      [[one], [one, two]].each do |paths|
        text = Lens::Corpus.gather(paths)[:text]
        prompt = Lens::Shape.new(corpus: text).send(:build_prompt)

        assert_equal Encoding::UTF_8, text.encoding
        assert_includes prompt, "Small objects — always."
      end
    end
  end

  def test_file_that_is_not_utf8_raises_naming_the_file
    latin1 = write("latin1.md", "caf\xE9 rules\n".b)

    error = assert_raises(Lens::Corpus::NotUTF8) { Lens::Corpus.gather([@a, latin1]) }
    assert_includes error.message, latin1
  end

  # The recorded sha256 has to describe the bytes sent to the model, so a file
  # edited between two reads must not be able to split them.
  def test_each_file_is_read_once
    reads = Hash.new(0)
    counting = lambda do |original|
      lambda do |path, *args, **kwargs|
        reads[path] += 1
        original.call(path, *args, **kwargs)
      end
    end

    File.stub(:read, counting.call(File.method(:read))) do
      File.stub(:binread, counting.call(File.method(:binread))) do
        Lens::Corpus.gather([@a, @b])
      end
    end

    assert_equal({ @a => 1, @b => 1 }, reads)
  end

  def test_missing_path_raises
    assert_raises(Lens::Corpus::Missing) { Lens::Corpus.gather([File.join(@tmp, "nope.md")]) }
  end

  def test_empty_directory_raises
    empty = File.join(@tmp, "empty")
    FileUtils.mkdir_p(empty)

    assert_raises(Lens::Corpus::Empty) { Lens::Corpus.gather([empty]) }
  end
end
