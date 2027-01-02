# frozen_string_literal: true

module Lens
  # Makes a cast body safe to load as plain text.
  #
  # Claude Code treats three things in a SKILL.md body as instructions to
  # itself: !`cmd` at the start of a line or after whitespace, a fence opened
  # with ```!, and $ARGUMENTS. The first two run a shell command when the
  # skill loads, even inside a code span or an ordinary fence, and a command
  # that isn't allowed stops the skill from loading. The third is replaced by
  # whatever the user typed, or by nothing. A lens body is a checklist and
  # never means any of them, but a corpus about skills makes the model quote
  # them. https://code.claude.com/docs/en/skills
  module Inert
    BANG_SPAN = /(?<!\S)!(?=`)/
    BANG_FENCE = /^([^\S\n]*`{3,})!/
    ARGUMENTS = /(?<!\\)\$(?=ARGUMENTS)/

    module_function

    def escape(body)
      body.gsub(BANG_FENCE) { "#{Regexp.last_match(1)} !" }
          .gsub(BANG_SPAN) { "\\!" }
          .gsub(ARGUMENTS) { "\\$" }
    end
  end
end
