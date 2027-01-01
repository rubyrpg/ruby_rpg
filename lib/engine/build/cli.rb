# frozen_string_literal: true

require "optparse"

module Engine
  module Build
    # `build` command line interface.
    class CLI
      def self.run(argv, out: $stdout, err: $stderr, env: ENV, runner: nil)
        new(argv, out: out, err: err, env: env, runner: runner).run
      end

      def initialize(argv, out:, err:, env:, runner: nil)
        @argv = argv.dup
        @out = out
        @err = err
        @env = env
        @runner = runner
      end

      def run
        command = @argv.first
        case command
        when nil
          build_command(@argv)
        when "-h", "--help", "help"
          @out.puts(help_text)
          0
        when "build"
          @argv.shift
          build_command(@argv)
        when "workflow"
          @argv.shift
          workflow_command(@argv)
        else
          if command.start_with?("-")
            build_command(@argv)
          else
            @err.puts "build: unknown command '#{command}'"
            @err.puts
            @err.puts help_text
            1
          end
        end
      rescue OptionParser::ParseError => e
        @err.puts "build: #{e.message}"
        1
      rescue Error => e
        @err.puts "build: #{e.message}"
        1
      rescue Interrupt
        @err.puts "build: interrupted"
        130
      end

      private

      def help_text
        <<~HELP
          Usage: build [COMMAND] [OPTIONS]

          Builds distributable packages for a ruby_rpg game. Run from the game root
          (the directory containing Gemfile and ruby_rpg.yml).

          Commands:
            build       Build a package for the current platform (default)
            workflow    Generate a GitHub Actions workflow that builds all platforms
            help        Show this help

          Each command accepts --root and --config:
            --root DIR       Game root directory (default: current directory)
            --config PATH    Path to ruby_rpg.yml (default: <root>/ruby_rpg.yml)

          Run `build build --help` or `build workflow --help` for command options.
        HELP
      end

      def build_command(argv)
        options = {}
        parser = OptionParser.new do |opts|
          opts.banner = "Usage: build [build] [options]"
          opts.separator ""
          opts.separator "Build options:"
          opts.on("--root DIR", "Game root directory (default: current directory)") { |v| options[:root] = v }
          opts.on("--config PATH", "Path to ruby_rpg.yml (default: <root>/ruby_rpg.yml)") { |v| options[:config] = v }
          opts.on("--platform PLATFORM", %w[windows linux macos],
                  "Target platform: windows, linux or macos (default: host)") do |v|
            options[:platform] = v.to_sym
          end
          opts.on("--version VERSION", "Version stamped into VERSION.txt (default: timestamp)") { |v| options[:version] = v }
          opts.on("--output-dir DIR", "Directory for the packaged zip (default: <root>/dist)") { |v| options[:output_dir] = v }
          opts.on("--linux-container IMAGE", "Build Linux inside this Docker image (e.g. the sniper SDK)") do |v|
            options[:linux_container] = v
          end
          opts.on("--[no-]include-steam-appid", "Include steam_appid.txt in the package (local testing only)") do |v|
            options[:include_steam_appid] = v
          end
          opts.on("-h", "--help", "Show this help") { options[:help] = true }
        end

        remaining = parser.parse(argv)
        if options[:help]
          @out.puts(parser)
          return 0
        end
        unless remaining.empty?
          raise Error, "Unexpected argument(s): #{remaining.join(' ')}"
        end

        project = load_project(options)
        version = options[:version] || @env["BUILD_VERSION"] || Time.now.utc.strftime("%Y%m%d-%H%M%S")
        version = version.to_s.strip
        raise Error, "Build version cannot be empty" if version.empty?

        platform = options[:platform] || Host.platform
        output_dir = if options[:output_dir]
                       File.expand_path(options[:output_dir], project.root)
                     else
                       File.join(project.root, "dist")
                     end

        builder_class = case platform
                        when :windows then WindowsBuilder
                        when :linux then LinuxBuilder
                        when :macos then MacOSBuilder
                        else raise Error, "Unknown platform: #{platform}"
                        end

        runner = @runner || Runner.new(out: @out)
        builder = builder_class.new(project, runner: runner, out: @out, version: version, output_dir: output_dir)
        artifact = builder.build
        @out.puts(artifact)
        0
      end

      def workflow_command(argv)
        options = {}
        parser = OptionParser.new do |opts|
          opts.banner = "Usage: build workflow [options]"
          opts.separator ""
          opts.separator "Generates a GitHub Actions workflow that builds Windows, Linux and"
          opts.separator "macOS packages and attaches them to a single release."
          opts.separator ""
          opts.on("--root DIR", "Game root directory (default: current directory)") { |v| options[:root] = v }
          opts.on("--config PATH", "Path to ruby_rpg.yml (default: <root>/ruby_rpg.yml)") { |v| options[:config] = v }
          opts.on("--output PATH", "Output file (default: <root>/.github/workflows/build.yml)") { |v| options[:output] = v }
          opts.on("--force", "Overwrite the output file if it already exists") { options[:force] = true }
          opts.on("-h", "--help", "Show this help") { options[:help] = true }
        end

        remaining = parser.parse(argv)
        if options[:help]
          @out.puts(parser)
          return 0
        end
        unless remaining.empty?
          raise Error, "Unexpected argument(s): #{remaining.join(' ')}"
        end

        project = load_project(options)
        output = if options[:output]
                   File.expand_path(options[:output], project.root)
                 else
                   File.join(project.root, ".github", "workflows", "build.yml")
                 end

        path = WorkflowGenerator.new(project).generate(output, force: options[:force] || false)
        @out.puts "Wrote #{path}"
        0
      end

      def load_project(options)
        root = options[:root] ? File.expand_path(options[:root]) : Dir.pwd
        Project.load(
          root: root,
          config_path: options[:config],
          include_steam_appid: options[:include_steam_appid],
          linux_container: options[:linux_container]
        )
      end
    end
  end
end
