# frozen_string_literal: true

require "erb"
require "etc"
require "fileutils"
require "rbconfig"

module Engine
  module Build
    # Shared staging/file helpers for the platform builders.
    class Builder
      attr_reader :project, :runner, :version, :output_dir, :out

      def initialize(project, runner: Runner.new, out: $stdout, version:, output_dir: nil)
        @project = project
        @runner = runner
        @out = out
        @version = version
        @output_dir = output_dir || File.join(project.root, "dist")
        @archive_dir = nil
      end

      def platform
        raise NotImplementedError
      end

      def build
        raise NotImplementedError
      end

      def artifact_path
        File.join(output_dir, "#{project.name}-#{platform}.zip")
      end

      def work_dir
        File.join(project.root, "tmp", "ruby_rpg_build")
      end

      def staging_dir
        File.join(work_dir, "staged")
      end

      protected

      def log(message)
        out.puts "[build] #{message}"
        out.flush
      end

      def validate_project!
        unless File.file?(project.gemfile)
          raise Error, "Gemfile not found in #{project.root}"
        end
      end

      # Writes the build version to the game's configured version file so it is
      # picked up by code that reads it at runtime (and is packaged).
      def stamp_version_file!
        return unless project.version_file

        path = project.version_file_path
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, "#{version}\n")
        log "Stamped version #{version} into #{project.version_file}"
      end

      def write_version_txt!(dest_root)
        File.write(File.join(dest_root, "VERSION.txt"), "#{version}\n")
      end

      def copy_steam_appid!(dest_path)
        return unless project.include_steam_appid

        source = File.join(project.root, "steam_appid.txt")
        unless File.file?(source)
          raise Error, "steam_appid.txt not found at #{source} (required by --include-steam-appid)"
        end
        FileUtils.mkdir_p(File.dirname(dest_path))
        FileUtils.cp(source, dest_path)
        log "Included steam_appid.txt"
      end

      # Copies every include path (and the entry script if not covered by an
      # include) from the game root into dest_root, preserving relative paths.
      def copy_includes!(dest_root)
        project.ship_paths.each do |path|
          source = File.join(project.root, path)
          dest = File.join(dest_root, path)
          FileUtils.mkdir_p(File.dirname(dest))
          FileUtils.cp_r(source, dest, preserve: true)
        end
      end

      def clean_dir!(dir)
        FileUtils.rm_rf(dir)
        FileUtils.mkdir_p(dir)
      end

      # Copy a directory to a new path (dest must not exist).
      def copy_dir(source, dest)
        raise Error, "Cannot copy #{source}: it does not exist" unless File.exist?(source)

        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.cp_r(source, dest, preserve: true)
      end

      # Environment for commands that run under the *host* Ruby (bundle, gem,
      # rake, ocran, gcc). Clears Bundler's injected variables so child
      # processes don't inherit the `bundle exec build` context. GEM_HOME and
      # GEM_PATH are kept: they point at wherever the host bundle lives.
      def host_env(extra = {})
        env = {}
        ENV.each_key do |key|
          if bundler_env_key?(key)
            env[key] = nil
          end
        end
        env["PATH"] = host_path
        env.merge(extra)
      end

      # RubyInstaller's Devkit ships gcc under the Ruby prefix but does not
      # always put it on PATH, so prepend it when present. This makes both
      # `rake compile` for game extensions and the launcher gcc step work.
      def host_path
        prefix = RbConfig::CONFIG["prefix"]
        devkit_dirs = %w[msys64/ucrt64/bin msys64/mingw64/bin msys64/usr/bin]
                       .map { |dir| File.expand_path(dir, prefix) }
                       .select { |dir| File.directory?(dir) }
        (devkit_dirs + [ENV["PATH"]]).compact.join(File::PATH_SEPARATOR)
      end

      def bundle_env(extra = {})
        host_env({
          "BUNDLE_GEMFILE" => project.gemfile,
          "BUNDLE_WITHOUT" => "development:test"
        }.merge(extra))
      end

      # Environment for commands that run under a *bundled* Ruby built by the
      # tool (dist-ruby). All host RubyGems/Bundler variables are cleared so
      # the target interpreter only sees its own gems.
      def target_env(extra = {})
        env = {
          "RUBYOPT" => nil,
          "RUBYLIB" => nil,
          "RUBYGEMS_GEMDEPS" => nil,
          "GEM_HOME" => nil,
          "GEM_PATH" => nil
        }
        ENV.each_key do |key|
          env[key] = nil if key.start_with?("BUNDLE", "BUNDLER")
        end
        env["PATH"] = [File.join(dist_ruby, "bin"), ENV["PATH"]].compact.join(File::PATH_SEPARATOR)
        env["BUNDLE_GEMFILE"] = project.gemfile
        env["BUNDLE_WITHOUT"] = "development:test"
        # Ignore the game's .bundle/config so a locally configured BUNDLE_PATH
        # doesn't install target gems outside the bundled Ruby.
        env["BUNDLE_IGNORE_CONFIG"] = "true"
        env.merge(extra)
      end

      def dist_ruby
        File.join(work_dir, "dist-ruby")
      end

      def ruby_base
        File.join(work_dir, "ruby-base")
      end

      def target_ruby
        File.join(dist_ruby, "bin", "ruby")
      end

      # Runs bundle install / rake compile with the host Ruby. Used on Windows,
      # where ocran packages the host Ruby.
      def bundle_install_host!
        log "Installing gems (without development, test)"
        runner.run(RbConfig.ruby, "-S", "bundle", "install",
                   env: bundle_env, chdir: project.root)
      end

      def compile_extensions_host!
        return unless project.compile?

        log "Compiling C extensions"
        ensure_host_gem!("rake-compiler")
        runner.run(RbConfig.ruby, "-S", "rake", "compile",
                   env: bundle_env, chdir: project.root)
      end

      def ensure_host_gem!(name)
        installed = runner.capture?(RbConfig.ruby, "-S", "gem", "list", "-i", name, env: host_env)
        return if installed && installed.strip == "true"

        log "Installing #{name} gem"
        runner.run(RbConfig.ruby, "-S", "gem", "install", name, "--no-document",
                   env: host_env)
      end

      def cpu_count
        Etc.nprocessors
      rescue StandardError
        1
      end

      def render_template(name, locals)
        path = File.expand_path(File.join("templates", name), __dir__)
        template = File.read(path)
        ERB.new(template, trim_mode: "-").result_with_hash(locals)
      end

      def c_escape(string)
        string.to_s.gsub(/[\\"\n\r\t]/) do |char|
          case char
          when "\\" then "\\\\"
          when "\"" then "\\\""
          when "\n" then "\\n"
          when "\r" then "\\r"
          when "\t" then "\\t"
          end
        end
      end

      def xml_escape(string)
        string.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
              .gsub("\"", "&quot;").gsub("'", "&apos;")
      end

      private

      def bundler_env_key?(key)
        key == "RUBYOPT" ||
          key == "RUBYLIB" ||
          key == "RUBYGEMS_GEMDEPS" ||
          key.start_with?("BUNDLE") ||
          key.start_with?("BUNDLER")
      end
    end
  end
end
