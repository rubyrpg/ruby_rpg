# frozen_string_literal: true

require_relative "spec_helpers"

RSpec.describe Engine::Build::LinuxBuilder do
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
      linux_libs:
        - libssl.so.*
        - libglfw.so.3*
    YAML
  end

  let(:files) do
    project_files.merge(
      "my_game/main.rb" => "puts 'hello'\n",
      "vendor/steam/libsteam_api.so" => "",
      "steam_appid.txt" => "12345\n",
      "Rakefile" => "require 'rake/extensiontask'\nRake::ExtensionTask.new('my_game_ext')\n"
    )
  end

  before do
    allow(Engine::Build::Host).to receive(:windows?).and_return(false)
  end

  def prepare_work_dir(root)
    work = File.join(root, "tmp", "ruby_rpg_build")
    FileUtils.mkdir_p(File.join(work, "dist-ruby", "bin"))
    File.write(File.join(work, "dist-ruby", "bin", "ruby"), "fake ruby")
    libs = File.join(work, "linux-libs")
    FileUtils.mkdir_p(libs)
    File.write(File.join(libs, "libssl.so.3"), "ssl")
    File.write(File.join(libs, "ca-certificates.crt"), "certs")
  end

  def build_project(root, include_steam_appid: false, linux_container: nil, capture_output: "")
    project = Engine::Build::Project.load(root: root,
                                          include_steam_appid: include_steam_appid,
                                          linux_container: linux_container)
    runner = fake_runner(capture_output: capture_output) do |call|
      if call[:type] == :run && call[:cmd].first == "zip"
        FileUtils.mkdir_p(File.dirname(call[:cmd][2]))
        File.write(call[:cmd][2], "zip")
      end
    end
    builder = described_class.new(project, runner: runner, out: StringIO.new,
                                           version: "20270101-120000",
                                           output_dir: File.join(root, "dist"))
    [builder, runner]
  end

  it "runs the toolchain script natively on Linux and stages a portable package" do
    allow(Engine::Build::Host).to receive(:linux?).and_return(true)
    with_project(config: config, files: files) do |root|
      prepare_work_dir(root)
      builder, runner = build_project(root, include_steam_appid: true)
      artifact = builder.build

      expect(artifact).to eq(File.join(root, "dist", "my_game-linux.zip"))
      expect(File.file?(artifact)).to be(true)

      script = File.read(File.join(root, "tmp", "ruby_rpg_build", "linux_toolchain.sh"))
      expect(script).to include("./configure --prefix=\"$WORK/ruby-base\" --enable-load-relative --disable-install-doc")
      expect(script).to include("https://cache.ruby-lang.org/pub/ruby/3.4/ruby-$RUBY_VERSION.tar.gz")
      expect(script).to include("cp -a \"$WORK/ruby-base\" \"$WORK/dist-ruby\"")
      expect(script).to include("export PATH=\"$WORK/dist-ruby/bin:$PATH\"")
      expect(script).to include("unset RUBYOPT RUBYLIB RUBYGEMS_GEMDEPS GEM_HOME GEM_PATH")
      expect(script).to include("export BUNDLE_GEMFILE=\"$ROOT/Gemfile\"")
      expect(script).to include("export BUNDLE_WITHOUT=\"development:test\"")
      expect(script).to include("export BUNDLE_IGNORE_CONFIG=\"true\"")
      expect(script).to include("bundle install")
      expect(script).to include("gem install rake-compiler --no-document")
      expect(script).to include("rake compile")
      expect(script).to include("find_lib libssl.so")
      expect(script).to include("find_lib libglfw.so.3")
      expect(script).to include("/etc/ssl/certs/ca-certificates.crt")
      expect(script).not_to include("apt-get")
      expect(script).not_to include("chown -R")

      sh_call = runner.find_call(:run, "sh", "-c")
      expect(sh_call).not_to be_nil
      expect(sh_call[:cmd][2]).to eq(script)
      expect(sh_call[:chdir]).to eq(root)
      expect(sh_call[:echo]).to be(false)

      staging = File.join(root, "tmp", "ruby_rpg_build", "staged")
      expect(File.file?(File.join(staging, "ruby", "bin", "ruby"))).to be(true)
      expect(File.file?(File.join(staging, "bin", "run"))).to be(true)
      expect(File.file?(File.join(staging, "my_game", "main.rb"))).to be(true)
      expect(File.file?(File.join(staging, "vendor", "linux", "libssl.so.3"))).to be(true)
      expect(File.file?(File.join(staging, "vendor", "linux", "ca-certificates.crt"))).to be(true)
      expect(File.file?(File.join(staging, "vendor", "steam", "libsteam_api.so"))).to be(true)
      expect(File.read(File.join(staging, "VERSION.txt"))).to eq("20270101-120000\n")
      expect(File.read(File.join(staging, "steam_appid.txt"))).to eq("12345\n")
      expect(File.read(File.join(staging, "my_game", "version.txt"))).to eq("20270101-120000\n")

      launcher = File.read(File.join(staging, "my_game.sh"))
      expect(launcher).to include('#!/bin/sh')
      expect(launcher).to include('export LD_LIBRARY_PATH="$DIR/vendor/linux${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"')
      expect(launcher).to include('export SSL_CERT_FILE="${SSL_CERT_FILE:-$DIR/vendor/linux/ca-certificates.crt}"')
      expect(launcher).to include('exec "$DIR/ruby/bin/ruby" -EUTF-8 "$DIR/bin/run" "$@" > "$DIR/my_game.log" 2>&1')

      zip_call = runner.find_call(:run, "zip", "-qry")
      expect(zip_call).not_to be_nil
      expect(zip_call[:cmd]).to eq(["zip", "-qry", artifact, "."])
      expect(zip_call[:chdir]).to eq(staging)
    end
  end

  it "builds inside a Docker container when linux_container is configured" do
    with_project(config: config, files: files) do |root|
      prepare_work_dir(root)
      builder, runner = build_project(root, linux_container: "registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest")
      builder.build

      script = File.read(File.join(root, "tmp", "ruby_rpg_build", "linux_toolchain.sh"))
      expect(script).to include("export DEBIAN_FRONTEND=noninteractive")
      expect(script).to include("apt-get update")
      expect(script).to include("apt-get install -y --no-install-recommends")
      expect(script).to include("libyaml-dev")
      expect(script).to include("libglew-dev")
      expect(script).to include("libglfw3")

      uid = Process.respond_to?(:uid) ? Process.uid : 0
      gid = Process.respond_to?(:gid) ? Process.gid : 0
      expect(script).to include(%(chown -R #{uid}:#{gid} "$WORK" "$ROOT/bin" "$ROOT/my_game" "$ROOT/vendor/steam"))
      expect(script).to include(%(chown #{uid}:#{gid} "$ROOT/Gemfile.lock"))

      docker_call = runner.find_call(:run, "docker", "run")
      expect(docker_call).not_to be_nil
      cmd = docker_call[:cmd]
      expect(cmd).to include("--rm", "--entrypoint", "/bin/sh")
      expect(cmd).to include("-v", "#{root}:#{root}")
      expect(cmd).to include("-w", root)
      expect(cmd).to include("HOME=/tmp")
      expect(cmd).to include("DEBIAN_FRONTEND=noninteractive")
      expect(cmd).to include("registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest")
      expect(cmd[cmd.index("-c") + 1]).to eq(script)
      expect(docker_call[:echo]).to be(false)
      expect(runner.find_call(:run, "sh", "-c")).to be_nil
    end
  end

  it "skips library lookup and extension compilation when configured to" do
    config_without = <<~YAML
      name: my_game
      entry: bin/run
      include:
        - bin
        - my_game
      compile: false
      linux_libs: []
    YAML
    allow(Engine::Build::Host).to receive(:linux?).and_return(true)
    with_project(config: config_without, files: files) do |root|
      prepare_work_dir(root)
      builder, = build_project(root)
      builder.build

      script = File.read(File.join(root, "tmp", "ruby_rpg_build", "linux_toolchain.sh"))
      expect(script).not_to include("find_lib")
      expect(script).not_to include("ldconfig")
      expect(script).not_to include("rake compile")
      expect(script).not_to include("rake-compiler")
    end
  end

  it "raises a clear error when the toolchain does not produce the bundled Ruby" do
    allow(Engine::Build::Host).to receive(:linux?).and_return(true)
    with_project(config: config, files: files) do |root|
      builder, = build_project(root)
      expect { builder.build }
        .to raise_error(Engine::Build::Error, /Relocatable Ruby was not produced/)
    end
  end

  it "refuses Linux builds without a container on non-Linux hosts" do
    allow(Engine::Build::Host).to receive(:linux?).and_return(false)
    with_project(config: config, files: files) do |root|
      builder, = build_project(root)
      expect { builder.build }
        .to raise_error(Engine::Build::Error, /must be built on Linux/)
    end
  end

  it "refuses container builds from Windows" do
    allow(Engine::Build::Host).to receive(:windows?).and_return(true)
    with_project(config: config, files: files) do |root|
      builder, = build_project(root, linux_container: "image")
      expect { builder.build }
        .to raise_error(Engine::Build::Error, /not supported/)
    end
  end
end
