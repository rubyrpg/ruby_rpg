# frozen_string_literal: true

require_relative "spec_helpers"

RSpec.describe Engine::Build::MacOSBuilder do
  include BuildSpecHelpers

  let(:config) do
    <<~YAML
      name: my_game
      title: My Game
      entry: bin/run
      include:
        - bin
        - my_game
        - vendor/steam
      version_file: my_game/version.txt
      ruby_version: "3.4.4"
      libyaml_version: "0.2.5"
      openssl_version: "3.5.1"
      bundle_id: com.example.my-game
      macos_version: "2.3.4"
      macos_min_version: "13.0"
      include_steam_appid: true
    YAML
  end

  let(:files) do
    project_files.merge(
      "my_game/main.rb" => "puts 'hello'\n",
      "vendor/steam/libsteam_api.dylib" => "",
      "steam_appid.txt" => "12345\n",
      "Rakefile" => "require 'rake/extensiontask'\nRake::ExtensionTask.new('my_game_ext')\n"
    )
  end

  before do
    allow(Engine::Build::Host).to receive(:macos?).and_return(true)
    allow(Engine::Build::Host).to receive(:cpu_arch).and_return("arm64")
  end

  def prepare_ruby_base(root)
    ruby_base = File.join(root, "tmp", "ruby_rpg_build", "ruby-base")
    FileUtils.mkdir_p(File.join(ruby_base, "bin"))
    File.write(File.join(ruby_base, "bin", "ruby"), "fake ruby")
    FileUtils.mkdir_p(File.join(ruby_base, "lib"))
    ruby_base
  end

  def build_project(root, capture_output: "", &handler)
    project = Engine::Build::Project.load(root: root)
    runner = fake_runner(capture_output: capture_output) do |call|
      if call[:type] == :run
        cmd = call[:cmd]
        if cmd.first == "ditto"
          FileUtils.mkdir_p(File.dirname(cmd.last))
          File.write(cmd.last, "zip")
        elsif handler
          handler.call(call)
        end
      end
    end
    builder = described_class.new(project, runner: runner, out: StringIO.new,
                                           version: "20270101-120000",
                                           output_dir: File.join(root, "dist"))
    [builder, runner]
  end

  it "stages, signs and packages the app bundle using a cached Ruby" do
    with_project(config: config, files: files) do |root|
      prepare_ruby_base(root)
      builder, runner = build_project(root)
      artifact = builder.build

      expect(artifact).to eq(File.join(root, "dist", "my_game-macos.zip"))
      expect(File.file?(artifact)).to be(true)
      expect(File.read(File.join(root, "my_game", "version.txt"))).to eq("20270101-120000\n")

      dist_ruby = File.join(root, "tmp", "ruby_rpg_build", "dist-ruby")
      target_ruby = File.join(dist_ruby, "bin", "ruby")

      bundle_call = runner.find_call(:run, target_ruby, "-S", "bundle", "install")
      expect(bundle_call).not_to be_nil
      expect(bundle_call[:env]["PATH"]).to start_with("#{File.join(dist_ruby, 'bin')}#{File::PATH_SEPARATOR}")
      expect(bundle_call[:env]["BUNDLE_GEMFILE"]).to eq(File.join(root, "Gemfile"))
      expect(bundle_call[:env]["BUNDLE_WITHOUT"]).to eq("development:test")
      expect(bundle_call[:env]["BUNDLE_IGNORE_CONFIG"]).to eq("true")
      expect(bundle_call[:env].keys).to include("RUBYOPT", "RUBYLIB", "GEM_HOME", "GEM_PATH")
      expect(bundle_call[:env]["RUBYOPT"]).to be_nil
      expect(bundle_call[:env]["GEM_HOME"]).to be_nil
      expect(bundle_call[:chdir]).to eq(root)

      gem_call = runner.find_call(:run, target_ruby, "-S", "gem", "install", "rake-compiler", "--no-document")
      expect(gem_call).not_to be_nil
      expect(gem_call[:env]["RUBYOPT"]).to be_nil
      rake_call = runner.find_call(:run, target_ruby, "-S", "rake", "compile")
      expect(rake_call).not_to be_nil

      app = File.join(root, "tmp", "ruby_rpg_build", "staged", "My Game.app")
      info = File.read(File.join(app, "Contents", "Info.plist"))
      expect(info).to include("<string>My Game</string>")
      expect(info).to include("<string>com.example.my-game</string>")
      expect(info).to include("<string>my_game</string>")
      expect(info).to include("<string>2.3.4</string>")
      expect(info).to include("<string>13.0</string>")
      expect(info).to include("<string>public.app-category.games</string>")

      launcher = File.read(File.join(app, "Contents", "MacOS", "my_game"))
      expect(launcher).to include('DIR="$(cd "$(dirname "$0")/../Resources" && pwd)"')
      expect(launcher).to include('exec "$DIR/ruby/bin/ruby" -EUTF-8 "$DIR/bin/run" "$@" > "$HOME/Library/Logs/my_game.log" 2>&1')

      resources = File.join(app, "Contents", "Resources")
      expect(File.file?(File.join(resources, "ruby", "bin", "ruby"))).to be(true)
      expect(File.file?(File.join(resources, "bin", "run"))).to be(true)
      expect(File.file?(File.join(resources, "my_game", "main.rb"))).to be(true)
      expect(File.file?(File.join(resources, "vendor", "steam", "libsteam_api.dylib"))).to be(true)
      expect(File.read(File.join(resources, "my_game", "version.txt"))).to eq("20270101-120000\n")
      expect(File.read(File.join(resources, "VERSION.txt"))).to eq("20270101-120000\n")
      expect(File.read(File.join(resources, "steam_appid.txt"))).to eq("12345\n")

      codesign_call = runner.find_call(:run, "codesign", "--force", "--deep", "-s", "-")
      expect(codesign_call).not_to be_nil
      expect(codesign_call[:cmd].last).to eq(app)

      ditto_call = runner.find_call(:run, "ditto", "-c", "-k", "--keepParent")
      expect(ditto_call).not_to be_nil
      expect(ditto_call[:cmd].last(2)).to eq([app, artifact])
    end
  end

  it "builds static libyaml, OpenSSL and Ruby from source when nothing is cached" do
    with_project(config: config, files: files.reject { |p, _| p == "Rakefile" }) do |root|
      builder, runner = build_project(root) do |call|
        cmd = call[:cmd]
        chdir = call[:chdir].to_s
        work = File.join(root, "tmp", "ruby_rpg_build")
        if cmd.first == "curl"
          dest = cmd[cmd.index("-o") + 1]
          FileUtils.mkdir_p(File.dirname(dest))
          File.write(dest, "tarball")
        elsif cmd.first == "tar"
          archive = File.basename(cmd[2])
          dest = cmd[cmd.index("-C") + 1]
          FileUtils.mkdir_p(File.join(dest, archive.sub(/\.tar\.gz\z/, "")))
        elsif cmd.first == "make" && cmd.include?("install_sw")
          lib = File.join(work, "static-deps", "lib")
          FileUtils.mkdir_p(lib)
          File.write(File.join(lib, "libssl.a"), "")
        elsif cmd.first == "make" && cmd.include?("install") && chdir.include?("yaml-")
          lib = File.join(work, "static-deps", "lib")
          FileUtils.mkdir_p(lib)
          File.write(File.join(lib, "libyaml.a"), "")
        elsif cmd.first == "make" && cmd.include?("install") && chdir.include?("ruby-")
          bin = File.join(work, "ruby-base", "bin")
          FileUtils.mkdir_p(bin)
          File.write(File.join(bin, "ruby"), "fake ruby")
        end
      end
      builder.build

      work = File.join(root, "tmp", "ruby_rpg_build")
      curl_urls = runner.commands(:run).select { |cmd| cmd.first == "curl" }.map(&:last)
      expect(curl_urls).to include(
        "https://github.com/yaml/libyaml/releases/download/0.2.5/yaml-0.2.5.tar.gz",
        "https://github.com/openssl/openssl/releases/download/openssl-3.5.1/openssl-3.5.1.tar.gz",
        "https://cache.ruby-lang.org/pub/ruby/3.4/ruby-3.4.4.tar.gz"
      )

      yaml_configure = runner.find_call(:run, "./configure", "--disable-shared", "--prefix=#{File.join(work, 'static-deps')}")
      expect(yaml_configure).not_to be_nil
      expect(yaml_configure[:chdir]).to eq(File.join(work, "yaml-0.2.5"))

      openssl_configure = runner.find_call(:run, "./Configure", "darwin64-arm64-cc", "no-shared", "no-tests")
      expect(openssl_configure).not_to be_nil
      expect(openssl_configure[:cmd]).to include("--prefix=#{File.join(work, 'static-deps')}", "--libdir=lib")
      expect(openssl_configure[:chdir]).to eq(File.join(work, "openssl-3.5.1"))

      ruby_configure = runner.find_call(:run, "./configure", "--enable-load-relative", "--without-gmp")
      expect(ruby_configure).not_to be_nil
      expect(ruby_configure[:cmd]).to include(
        "--prefix=#{File.join(work, 'ruby-base')}",
        "--with-openssl-dir=#{File.join(work, 'static-deps')}",
        "--with-libyaml-dir=#{File.join(work, 'static-deps')}"
      )
      expect(ruby_configure[:chdir]).to eq(File.join(work, "ruby-3.4.4"))

      # compile is auto and there is no Rakefile
      expect(runner.commands(:run).any? { |cmd| cmd.include?("rake") }).to be(false)
    end
  end

  it "skips static dependency builds when they are already cached" do
    with_project(config: config, files: files.reject { |p, _| p == "Rakefile" }) do |root|
      work = File.join(root, "tmp", "ruby_rpg_build")
      FileUtils.mkdir_p(File.join(work, "static-deps", "lib"))
      File.write(File.join(work, "static-deps", "lib", "libyaml.a"), "")
      File.write(File.join(work, "static-deps", "lib", "libssl.a"), "")

      builder, runner = build_project(root) do |call|
        cmd = call[:cmd]
        if cmd.first == "curl"
          dest = cmd[cmd.index("-o") + 1]
          FileUtils.mkdir_p(File.dirname(dest))
          File.write(dest, "tarball")
        elsif cmd.first == "tar"
          archive = File.basename(cmd[2])
          dest = cmd[cmd.index("-C") + 1]
          FileUtils.mkdir_p(File.join(dest, archive.sub(/\.tar\.gz\z/, "")))
        elsif cmd.first == "make" && cmd.include?("install") && call[:chdir].to_s.include?("ruby-")
          bin = File.join(work, "ruby-base", "bin")
          FileUtils.mkdir_p(bin)
          File.write(File.join(bin, "ruby"), "fake ruby")
        end
      end
      builder.build

      urls = runner.commands(:run).select { |cmd| cmd.first == "curl" }.map(&:last)
      expect(urls).to eq(["https://cache.ruby-lang.org/pub/ruby/3.4/ruby-3.4.4.tar.gz"])
      expect(runner.find_call(:run, "./Configure")).to be_nil
    end
  end

  it "fails when any bundled library references Homebrew" do
    with_project(config: config, files: files.reject { |p, _| p == "Rakefile" }) do |root|
      ruby_base = prepare_ruby_base(root)
      File.write(File.join(ruby_base, "lib", "foo.bundle"), "")

      builder, runner = build_project(root, capture_output: "/opt/homebrew/opt/openssl/lib/libssl.3.dylib")

      expect { builder.build }
        .to raise_error(Engine::Build::Error, /Homebrew dylib references found/)
      expect(runner.find_call(:capture, "otool", "-L").nil?).to be(false)
    end
  end

  it "refuses to build on non-arm64 hosts or non-macOS hosts" do
    allow(Engine::Build::Host).to receive(:cpu_arch).and_return("x86_64")
    with_project(config: config, files: files) do |root|
      builder, = build_project(root)
      expect { builder.build }.to raise_error(Engine::Build::Error, /require Apple Silicon/)
    end

    allow(Engine::Build::Host).to receive(:cpu_arch).and_return("arm64")
    allow(Engine::Build::Host).to receive(:macos?).and_return(false)
    with_project(config: config, files: files) do |root|
      builder, = build_project(root)
      expect { builder.build }.to raise_error(Engine::Build::Error, /must be built on macOS/)
    end
  end
end
