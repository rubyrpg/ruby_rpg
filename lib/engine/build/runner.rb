# frozen_string_literal: true

require "open3"
require "shellwords"

module Engine
  module Build
    # Runs external commands, echoing them to the build log. Commands are always
    # passed as argument arrays (no implicit shell) so paths containing spaces
    # work everywhere.
    class Runner
      attr_reader :out

      def initialize(out: $stdout)
        @out = out
      end

      # Runs a command, streaming its output. Raises CommandError on failure.
      def run(*cmd, env: {}, chdir: nil, echo: true)
        log_command(cmd) if echo
        options = {}
        options[:chdir] = chdir.to_s if chdir
        success = system(env, *cmd.map(&:to_s), **options)
        unless success
          status = $?&.exitstatus || 127
          raise CommandError.new(cmd.map(&:to_s).shelljoin, status)
        end

        true
      end

      # Runs a command and captures stdout+stderr. Raises CommandError on failure.
      def capture(*cmd, env: {}, chdir: nil, echo: true)
        log_command(cmd) if echo
        options = { chdir: chdir&.to_s }.compact
        output, status = Open3.capture2e(env, *cmd.map(&:to_s), **options)
        unless status.success?
          raise CommandError.new(cmd.map(&:to_s).shelljoin, status.exitstatus || 1)
        end

        output
      end

      # Like #capture, but returns nil instead of raising when the command fails.
      # Used for "is this tool installed?" probes.
      def capture?(*cmd, env: {}, chdir: nil, echo: true)
        log_command(cmd) if echo
        options = { chdir: chdir&.to_s }.compact
        output, status = Open3.capture2e(env, *cmd.map(&:to_s), **options)
        status.success? ? output : nil
      rescue SystemCallError
        nil
      end

      private

      def log_command(cmd)
        out.puts "  $ #{cmd.map(&:to_s).shelljoin}"
        out.flush
      end
    end
  end
end
