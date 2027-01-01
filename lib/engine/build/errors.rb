# frozen_string_literal: true

module Engine
  module Build
    # Base class for all build failures. The CLI catches this and exits with a
    # readable message instead of a Ruby backtrace.
    class Error < StandardError; end

    class ConfigError < Error; end

    class CommandError < Error
      attr_reader :command, :status

      def initialize(command, status)
        @command = command
        @status = status
        super("Command failed (#{status}): #{command}")
      end
    end
  end
end
