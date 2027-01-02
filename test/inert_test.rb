# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class InertTest < Minitest::Test
  def test_escapes_a_command_at_line_start_after_whitespace_and_inside_a_span
    assert_equal "\\!`date`", Lens::Inert.escape("!`date`")
    assert_equal "run \\!`date` now", Lens::Inert.escape("run !`date` now")
    assert_equal "uses `` \\!`date` `` here", Lens::Inert.escape("uses `` !`date` `` here")
    assert_equal "```text\n\\!`date`\n```", Lens::Inert.escape("```text\n!`date`\n```")
  end

  def test_opens_up_a_command_fence
    assert_equal "a\n  ``` !\ndate\n  ```", Lens::Inert.escape("a\n  ```!\ndate\n  ```")
  end

  def test_escapes_the_arguments_placeholder_once
    once = Lens::Inert.escape("pass `$ARGUMENTS` or $ARGUMENTS[0]")
    assert_equal "pass `\\$ARGUMENTS` or \\$ARGUMENTS[0]", once
    assert_equal once, Lens::Inert.escape(once)
  end

  def test_leaves_text_claude_code_would_not_act_on
    body = "`save!` and update!`x`, `!git diff`, (!`date`), \\!`date`, `$1`, $200, `a != b`, ``` ! ```"
    assert_equal body, Lens::Inert.escape(body)
  end

  def test_skill_writer_writes_the_escaped_body
    Dir.mktmpdir do |dir|
      paths = Lens::SkillWriter.new(output_dir: File.join(dir, "x"), name: "x", description: "d",
                                    body: "1. **A** — if X, have you run !`date`?").write
      assert_includes File.read(paths[:skill_path]), "have you run \\!`date`?"
    end
  end
end
