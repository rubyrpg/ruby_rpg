# frozen_string_literal: true

require "yaml"

module Engine
  module Build
    # Reads a game's build settings from ruby_rpg.yml (all keys optional) and
    # derives sensible defaults for anything not specified.
    class Project
      CONFIG_FILE = "ruby_rpg.yml"

      DEFAULT_RUBY_VERSION = "3.4.4"
      DEFAULT_LIBYAML_VERSION = "0.2.5"
      DEFAULT_OPENSSL_VERSION = "3.5.1"
      DEFAULT_MACOS_VERSION = "1.0"
      DEFAULT_MACOS_MIN_VERSION = "12.0"
      DEFAULT_LINUX_CONTAINER = "registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest"

      # Shared libraries to ship next to the bundled Ruby on Linux. These are
      # the libraries the Steam Linux Runtime does not reliably provide.
      DEFAULT_LINUX_LIBS = %w[
        libglfw.so.3*
        libGLEW.so.*
        libffi.so.*
        libssl.so.*
        libcrypto.so.*
        libyaml-0.so.*
      ].freeze

      # Root entries ignored when "include" is not configured.
      DEFAULT_EXCLUDES = %w[
        spec test tmp dist build launcher steam_assets scripts vendor
        Gemfile Gemfile.lock Rakefile README.md ruby_rpg.yml
      ].freeze

      ALLOWED_KEYS = %w[
        name title entry include version_file ruby_version
        libyaml_version openssl_version bundle_id
        macos_version macos_min_version linux_libs linux_container
        compile include_steam_appid
      ].freeze

      attr_reader :root, :config_path, :name, :title, :entry, :includes,
                  :version_file, :ruby_version, :libyaml_version,
                  :openssl_version, :bundle_id, :macos_version,
                  :macos_min_version, :linux_libs

      # linux_container is the Docker image used for Linux builds (nil = build
      # natively on Linux). It can be overridden by the CLI.
      attr_accessor :linux_container, :include_steam_appid

      def self.load(root: Dir.pwd, config_path: nil, include_steam_appid: nil, linux_container: nil)
        root = File.expand_path(root)
        config_path = if config_path
                        File.expand_path(config_path, root)
                      else
                        File.join(root, CONFIG_FILE)
                      end

        raw = read_config(config_path)
        project = new(root, config_path, raw)
        project.include_steam_appid = include_steam_appid unless include_steam_appid.nil?
        project.linux_container = validate_linux_container(linux_container) unless linux_container.nil?
        project
      end

      def self.validate_linux_container(value)
        unless value.is_a?(String) && value.strip.match?(/\A[A-Za-z0-9._\/:@-]+\z/)
          raise ConfigError, "linux_container must be a Docker image name (letters, digits, . _ / : @ -)"
        end
        value.strip
      end

      def self.read_config(config_path)
        return {} unless File.exist?(config_path)
        raise ConfigError, "Config path is not a file: #{config_path}" unless File.file?(config_path)

        raw = YAML.safe_load_file(config_path, aliases: false)
        return {} if raw.nil?
        raise ConfigError, "#{config_path} must contain a YAML mapping of settings" unless raw.is_a?(Hash)

        raw = raw.transform_keys(&:to_s)
        unknown = raw.keys - ALLOWED_KEYS
        unless unknown.empty?
          raise ConfigError, "Unknown key(s) in #{File.basename(config_path)}: #{unknown.join(', ')}"
        end

        raw
      end

      def initialize(root, config_path, raw)
        @root = root
        @config_path = config_path

        @name = validate_name(raw.fetch("name", default_name))
        @title = validate_title(raw.fetch("title", default_title(@name)))
        @entry = normalize_relative(raw.fetch("entry", "bin/run"), "entry")
        unless File.file?(File.join(@root, @entry))
          raise ConfigError, "Entry script '#{@entry}' not found in #{@root} (set 'entry' in #{CONFIG_FILE})"
        end

        @includes = if raw.key?("include")
                      parse_includes(raw["include"])
                    else
                      auto_includes
                    end

        @version_file = if raw.key?("version_file") && !raw["version_file"].nil?
                          normalize_relative(raw["version_file"], "version_file")
                        end

        @ruby_version = validate_version(raw.fetch("ruby_version", DEFAULT_RUBY_VERSION), "ruby_version")
        @libyaml_version = validate_version(raw.fetch("libyaml_version", DEFAULT_LIBYAML_VERSION), "libyaml_version")
        @openssl_version = validate_version(raw.fetch("openssl_version", DEFAULT_OPENSSL_VERSION), "openssl_version")

        @bundle_id = raw.fetch("bundle_id", "com.rubyrpg.#{@name.tr('_', '-')}").to_s
        raise ConfigError, "bundle_id cannot be empty" if @bundle_id.strip.empty?

        @macos_version = raw.fetch("macos_version", DEFAULT_MACOS_VERSION).to_s
        @macos_min_version = raw.fetch("macos_min_version", DEFAULT_MACOS_MIN_VERSION).to_s

        @linux_libs = parse_string_list(raw.fetch("linux_libs", DEFAULT_LINUX_LIBS), "linux_libs")

        @linux_container = parse_linux_container(raw["linux_container"])
        @compile_setting = raw.fetch("compile", "auto")
        unless [true, false, "auto"].include?(@compile_setting)
          raise ConfigError, "compile must be true, false or \"auto\""
        end

        @include_steam_appid = raw.fetch("include_steam_appid", false)
        unless [true, false].include?(@include_steam_appid)
          raise ConfigError, "include_steam_appid must be true or false"
        end

        freeze_lists
      end

      def gemfile
        File.join(root, "Gemfile")
      end

      def ruby_series
        ruby_version.split(".")[0, 2].join(".")
      end

      def config_file
        File.basename(config_path)
      end

      # Paths (relative to root) that must end up in the packaged game. Adds the
      # entry script if none of the configured includes already covers it.
      def ship_paths
        paths = includes.dup
        paths << entry unless covered_by_include?(entry)
        paths
      end

      # Additional paths passed to ocran (it already packs the entry script).
      def ocran_extra_paths
        includes.reject { |path| path == entry }
      end

      # Whether the game has a Rakefile that compiles C extensions.
      def compile?
        case @compile_setting
        when true then true
        when false then false
        else
          rakefile = File.join(root, "Rakefile")
          File.file?(rakefile) && File.read(rakefile).match?(/ExtensionTask|task\s+:compile/)
        end
      end

      def version_file_path
        version_file && File.join(root, version_file)
      end

      def workflow_linux_container
        linux_container || DEFAULT_LINUX_CONTAINER
      end

      private

      def default_name
        basename = File.basename(root)
        basename.downcase.gsub(/[^a-z0-9_-]+/, "_").gsub(/\A_+|_+\z/, "")
      end

      def default_title(name)
        name.tr("_-", " ").split.map(&:capitalize).join(" ")
      end

      def validate_name(name)
        name = name.to_s
        unless name.match?(/\A[A-Za-z0-9_-]+\z/)
          raise ConfigError, "name must contain only letters, digits, '_' and '-' (got #{name.inspect})"
        end
        name
      end

      def validate_title(title)
        title = title.to_s
        raise ConfigError, "title cannot be empty" if title.strip.empty?
        if title.include?("/") || title.include?("\\")
          raise ConfigError, "title cannot contain path separators"
        end
        title
      end

      def normalize_relative(path, label)
        unless path.is_a?(String)
          raise ConfigError, "#{label} must be a string path relative to the game root"
        end
        path = path.tr("\\", "/").sub(%r{\A(\./)+}, "").squeeze("/")
        if path.empty? || path.start_with?("/") || path.match?(/\A[A-Za-z]:/)
          raise ConfigError, "#{label} must be a relative path inside the game root (got #{path.inspect})"
        end
        if path.split("/").include?("..") || path == "."
          raise ConfigError, "#{label} must stay inside the game root (got #{path.inspect})"
        end
        path
      end

      def parse_includes(value)
        list = parse_string_list(value, "include")
        if list.empty?
          raise ConfigError, "include cannot be empty (list files/directories relative to the game root)"
        end
        list.map do |path|
          normalized = normalize_relative(path, "include entry")
          unless File.exist?(File.join(root, normalized))
            raise ConfigError, "include path '#{normalized}' does not exist in #{root}"
          end
          normalized
        end.uniq
      end

      def auto_includes
        entries = Dir.children(root).reject do |child|
          child.start_with?(".") || DEFAULT_EXCLUDES.include?(child)
        end
        entries.sort.select { |child| File.exist?(File.join(root, child)) }.map do |child|
          normalize_relative(child, "include entry")
        end
      end

      def parse_string_list(value, label)
        unless value.is_a?(Array) && value.all? { |item| item.is_a?(String) }
          raise ConfigError, "#{label} must be a list of strings"
        end
        value.map(&:strip).reject(&:empty?)
      end

      def parse_linux_container(value)
        return nil if value.nil?

        self.class.validate_linux_container(value)
      end

      def validate_version(version, label)
        version = version.to_s
        unless version.match?(/\A\d+\.\d+\.\d+\z/)
          raise ConfigError, "#{label} must look like 3.4.4 (got #{version.inspect})"
        end
        version
      end

      def covered_by_include?(path)
        includes.any? do |include_path|
          include_path == path ||
            (File.directory?(File.join(root, include_path)) && path.start_with?("#{include_path}/"))
        end
      end

      def freeze_lists
        @includes.freeze
        @linux_libs.freeze
      end
    end
  end
end
