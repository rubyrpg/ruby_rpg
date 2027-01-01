# frozen_string_literal: true

require_relative "spec_helpers"

RSpec.describe Engine::Build::CLI do
  include BuildSpecHelpers

  def run_cli(argv, root: nil, runner: nil, env: {})
    out = StringIO.new
    err = StringIO.new
    args = root ? argv + ["--root", root] : argv
    status = described_class.run(args, out: out, err: err, env: env, runner: runner)
    [status, out.string, err.string]
  end

  it "prints help for the top-level command and subcommands" do
    status, out, err = run_cli(["--help"])
    expect(status).to eq(0)
    expect(out).to include("Usage: build [COMMAND] [OPTIONS]")
    expect(out).to include("build       Build a package for the current platform")
    expect(err).to eq("")

    status, out, = run_cli(["build", "--help"])
    expect(status).to eq(0)
    expect(out).to include("--platform PLATFORM")
    expect(out).to include("--linux-container IMAGE")
    expect(out).to include("--[no-]include-steam-appid")

    status, out, = run_cli(["workflow", "--help"])
    expect(status).to eq(0)
    expect(out).to include("--force")
  end

  it "reports unknown commands and bad options as errors" do
    status, _out, err = run_cli(["frobnicate"])
    expect(status).to eq(1)
    expect(err).to include("unknown command 'frobnicate'")

    status, _out, err = run_cli(["build", "--nope"])
    expect(status).to eq(1)
    expect(err).to include("invalid option")

    status, _out, err = run_cli(["build", "--platform", "amiga"])
    expect(status).to eq(1)
    expect(err).to include("invalid argument")

    status, _out, err = run_cli(["build", "extra"])
    expect(status).to eq(1)
    expect(err).to include("Unexpected argument")
  end

  it "generates a workflow file" do
    with_project(files: project_files) do |root|
      status, out, err = run_cli(["workflow", "--output", "custom/build.yml"], root: root)
      expect(status).to eq(0), err
      expect(err).to eq("")
      path = File.join(root, "custom", "build.yml")
      expect(File.file?(path)).to be(true)
      expect(out).to include("Wrote #{path}")
      expect(File.read(path)).to include("build-linux:")

      status, _out, err = run_cli(["workflow", "--output", "custom/build.yml"], root: root)
      expect(status).to eq(1)
      expect(err).to include("already exists")

      status, _out, err = run_cli(["workflow", "--output", "custom/build.yml", "--force"], root: root)
      expect(status).to eq(0), err
    end
  end

  it "writes the default workflow path under .github/workflows" do
    with_project(files: project_files) do |root|
      status, = run_cli(["workflow"], root: root)
      expect(status).to eq(0)
      expect(File.file?(File.join(root, ".github", "workflows", "build.yml"))).to be(true)
    end
  end

  it "reports configuration errors without a backtrace" do
    with_project(config: "name: bad name\n", files: project_files) do |root|
      status, _out, err = run_cli(["workflow"], root: root)
      expect(status).to eq(1)
      expect(err).to include("build: name must contain")
    end
  end

  it "dispatches build to the requested platform builder and reports platform errors" do
    with_project(files: project_files) do |root|
      allow(Engine::Build::Host).to receive(:macos?).and_return(false)
      status, _out, err = run_cli(["build", "--platform", "macos"], root: root, runner: fake_runner)
      expect(status).to eq(1)
      expect(err).to include("build: macOS packages must be built on macOS")
    end
  end

  it "passes build options through to the selected platform builder" do
    with_project(files: project_files) do |root|
      fake_builder = instance_double(Engine::Build::MacOSBuilder)
      artifact = File.join(root, "dist", "my_game-macos.zip")

      expect(Engine::Build::MacOSBuilder).to receive(:new) do |project, runner:, out:, version:, output_dir:|
        expect(project.include_steam_appid).to be(true)
        expect(project.linux_container).to eq("image:tag")
        expect(version).to eq("v1.2.3")
        expect(output_dir).to eq(File.join(root, "out"))
        expect(runner).to be_a(Engine::Build::Runner)
        fake_builder
      end
      expect(fake_builder).to receive(:build).and_return(artifact)

      status, out, err = run_cli(
        ["build", "--platform", "macos", "--linux-container", "image:tag",
         "--include-steam-appid", "--version", "v1.2.3", "--output-dir", "out"],
        root: root
      )
      expect(status).to eq(0), err
      expect(err).to eq("")
      expect(out).to include(artifact)
    end
  end

  it "uses BUILD_VERSION from the environment when --version is not given" do
    with_project(files: project_files) do |root|
      fake_builder = instance_double(Engine::Build::WindowsBuilder)
      expect(Engine::Build::WindowsBuilder).to receive(:new)
        .with(anything, hash_including(version: "env-version"))
        .and_return(fake_builder)
      expect(fake_builder).to receive(:build).and_return("artifact.zip")

      status, out, = run_cli(["build", "--platform", "windows"], root: root, env: { "BUILD_VERSION" => "env-version" })
      expect(status).to eq(0)
      expect(out).to include("artifact.zip")
    end
  end
end
