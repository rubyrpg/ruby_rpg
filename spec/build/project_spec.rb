# frozen_string_literal: true

require_relative "spec_helpers"

RSpec.describe Engine::Build::Project do
  include BuildSpecHelpers

  describe ".load" do
    it "derives defaults from a conventional game layout without a config file" do
      files = project_files.merge(
        "spec/foo_spec.rb" => "",
        "README.md" => "",
        ".github/workflows/test.yml" => "",
        "Gemfile.lock" => "",
        "tmp/stale.txt" => ""
      )
      with_project(files: files) do |root|
        project = described_class.load(root: root)

        expect(project.name).to eq("my_game")
        expect(project.title).to eq("My Game")
        expect(project.entry).to eq("bin/run")
        expect(project.includes).to eq(["assets", "bin", "my_game"])
        expect(project.ship_paths).to eq(["assets", "bin", "my_game"])
        expect(project.ocran_extra_paths).to eq(["assets", "bin", "my_game"])
        expect(project.version_file).to be_nil
        expect(project.ruby_version).to eq("3.4.4")
        expect(project.ruby_series).to eq("3.4")
        expect(project.libyaml_version).to eq("0.2.5")
        expect(project.openssl_version).to eq("3.5.1")
        expect(project.linux_libs).to eq(described_class::DEFAULT_LINUX_LIBS)
        expect(project.linux_container).to be_nil
        expect(project.workflow_linux_container).to eq(described_class::DEFAULT_LINUX_CONTAINER)
        expect(project.bundle_id).to eq("com.rubyrpg.my-game")
        expect(project.compile?).to be(false)
      end
    end

    it "loads an explicit impulse-response-style configuration" do
      config = <<~YAML
        name: impulse_response
        title: Impulse Response
        entry: bin/run
        include:
          - bin
          - lib
          - impulse_response
          - controller_config
          - vendor/steam
        version_file: impulse_response/version.txt
        ruby_version: "3.4.4"
        libyaml_version: "0.2.5"
        openssl_version: "3.5.1"
        bundle_id: com.maxhatfull.impulse-response
        linux_libs:
          - libssl.so.*
          - libcrypto.so.*
        linux_container: registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest
        compile: true
      YAML
      files = project_files.merge(
        "impulse_response/main.rb" => "",
        "controller_config/game_actions.vdf" => "",
        "vendor/steam/libsteam_api.so" => "",
        "lib/steam.rb" => "",
        "lib/steam_native.so" => ""
      )
      with_project(config: config, files: files) do |root|
        project = described_class.load(root: root)

        expect(project.name).to eq("impulse_response")
        expect(project.title).to eq("Impulse Response")
        expect(project.includes).to eq(%w[bin lib impulse_response controller_config vendor/steam])
        expect(project.ship_paths).to eq(%w[bin lib impulse_response controller_config vendor/steam])
        expect(project.ocran_extra_paths).to eq(%w[bin lib impulse_response controller_config vendor/steam])
        expect(project.version_file).to eq("impulse_response/version.txt")
        expect(project.version_file_path).to eq(File.join(root, "impulse_response/version.txt"))
        expect(project.bundle_id).to eq("com.maxhatfull.impulse-response")
        expect(project.linux_libs).to eq(["libssl.so.*", "libcrypto.so.*"])
        expect(project.linux_container).to eq("registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest")
        expect(project.compile?).to be(true)
      end
    end

    it "adds the entry script to the shipped paths when includes do not cover it" do
      with_project(config: "include:\n  - my_game\n", files: project_files) do |root|
        project = described_class.load(root: root)

        expect(project.includes).to eq(["my_game"])
        expect(project.ship_paths).to eq(["my_game", "bin/run"])
        expect(project.ocran_extra_paths).to eq(["my_game"])
      end
    end

    it "does not duplicate the entry script when an include directory covers it" do
      with_project(config: "include:\n  - bin\n  - my_game\n", files: project_files) do |root|
        project = described_class.load(root: root)

        expect(project.ship_paths).to eq(["bin", "my_game"])
      end
    end

    it "detects rake-compiler Rakefiles when compile is auto" do
      rakefile = <<~RUBY
        require "rake/extensiontask"
        Rake::ExtensionTask.new("my_game_ext")
      RUBY
      with_project(files: project_files.merge("Rakefile" => rakefile)) do |root|
        expect(described_class.load(root: root).compile?).to be(true)
      end

      with_project(files: project_files.merge("Rakefile" => "task :default\n")) do |root|
        expect(described_class.load(root: root).compile?).to be(false)
      end
    end

    it "allows compile to be disabled explicitly even with a Rakefile" do
      with_project(config: "compile: false\n",
                   files: project_files.merge("Rakefile" => "require 'rake/extensiontask'\n")) do |root|
        expect(described_class.load(root: root).compile?).to be(false)
      end
    end

    it "applies the CLI override for the Linux container" do
      with_project(files: project_files) do |root|
        project = described_class.load(root: root, linux_container: "my-image:latest")

        expect(project.linux_container).to eq("my-image:latest")
      end
    end

    it "rejects the removed include_steam_appid setting" do
      with_project(config: "include_steam_appid: true\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /Unknown key\(s\).*include_steam_appid/)
      end
    end

    it "accepts a custom config path relative to the game root" do
      with_project(files: project_files.merge("build.yaml" => "name: custom_name\n")) do |root|
        project = described_class.load(root: root, config_path: "build.yaml")

        expect(project.name).to eq("custom_name")
        expect(project.title).to eq("Custom Name")
      end
    end

    it "raises ConfigError for unknown keys" do
      with_project(config: "nmae: oops\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /Unknown key\(s\).*nmae/)
      end
    end

    it "raises ConfigError when the entry script does not exist" do
      with_project(config: "entry: nope.rb\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /Entry script 'nope.rb' not found/)
      end
    end

    it "raises ConfigError for an invalid name or title" do
      with_project(config: "name: bad name\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /name must contain/)
      end

      with_project(config: "title: bad/title\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /title cannot contain path separators/)
      end
    end

    it "raises ConfigError for invalid versions or compile settings" do
      with_project(config: "ruby_version: 3.4\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /ruby_version must look like/)
      end

      with_project(config: "compile: sometimes\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /compile must be true, false or "auto"/)
      end

      with_project(config: "linux_container: \"bad image\"\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /linux_container must be a Docker image name/)
      end
    end

    it "raises ConfigError for missing or escaping include paths" do
      with_project(config: "include:\n  - does_not_exist\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /include path 'does_not_exist' does not exist/)
      end

      with_project(config: "include:\n  - ../outside\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /must stay inside the game root/)
      end

      with_project(config: "include: bin\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /include must be a list of strings/)
      end
    end

    it "raises ConfigError for malformed YAML" do
      with_project(config: "- just\n- a list\n", files: project_files) do |root|
        expect { described_class.load(root: root) }
          .to raise_error(Engine::Build::ConfigError, /must contain a YAML mapping/)
      end
    end
  end
end
