# frozen_string_literal: true

require_relative "spec_helpers"

RSpec.describe Engine::Build::WindowsBuilder do
  include BuildSpecHelpers

  let(:config) do
    <<~YAML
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
    YAML
  end

  let(:files) do
    project_files.merge(
      "bin/run" => "#!/usr/bin/env ruby\nrequire_relative '../impulse_response/main'\n",
      "impulse_response/main.rb" => "puts 'game'\n",
      "lib/steam.rb" => "",
      "controller_config/game_actions.vdf" => "",
      "vendor/steam/steam_api64.dll" => "",
      "vendor/steam/libsteam_api.so" => "",
      "Rakefile" => "require 'rake/extensiontask'\nRake::ExtensionTask.new('steam_native')\n",
      "steam_appid.txt" => "12345\n"
    )
  end

  before do
    allow(Engine::Build::Host).to receive(:windows?).and_return(true)
    allow(Engine::Build::Host).to receive(:ruby_abi).and_return("3.4.0")
  end

  def run_build(root, include_steam_appid: false, runner: nil)
    project = Engine::Build::Project.load(root: root, include_steam_appid: include_steam_appid)
    runner ||= fake_runner do |call|
      if call[:type] == :run && call[:cmd].first == "gcc"
        exe = call[:cmd][call[:cmd].index("-o") + 1]
        FileUtils.mkdir_p(File.dirname(exe))
        File.write(exe, "MZ fake exe")
      end
    end
    archiver = BuildFakeArchiver.new
    builder = described_class.new(project, runner: runner, out: StringIO.new,
                                           version: "20270101-120000",
                                           output_dir: File.join(root, "dist"),
                                           archiver: archiver)
    [builder, runner, archiver]
  end

  it "builds a packaged zip with the native launcher, version file and ocran payload" do
    with_project(config: config, files: files) do |root|
      builder, runner, archiver = run_build(root, include_steam_appid: true)
      artifact = builder.build

      expect(artifact).to eq(File.join(root, "dist", "impulse_response-windows.zip"))
      expect(File.file?(artifact)).to be(true)
      expect(File.read(File.join(root, "impulse_response", "version.txt"))).to eq("20270101-120000\n")

      bundle_call = runner.find_call(:run, "bundle", "install")
      expect(bundle_call).not_to be_nil
      expect(bundle_call[:env]["BUNDLE_WITHOUT"]).to eq("development:test")
      expect(bundle_call[:env]["BUNDLE_GEMFILE"]).to eq(File.join(root, "Gemfile"))
      expect(bundle_call[:env]["RUBYOPT"]).to be_nil
      expect(bundle_call[:chdir]).to eq(root)

      rake_call = runner.find_call(:run, "rake", "compile")
      expect(rake_call).not_to be_nil
      expect(rake_call[:env]["BUNDLE_WITHOUT"]).to eq("development:test")

      ocran_call = runner.find_call(:run, "ocran")
      expect(ocran_call).not_to be_nil
      ocran_zip = File.join(root, "tmp", "ruby_rpg_build", "impulse_response-ocran.zip")
      expect(ocran_call[:cmd]).to eq([
        RbConfig.ruby, "-S", "ocran",
        "bin/run",
        "--gemfile", "Gemfile",
        "--add-all-core",
        "--gem-full",
        "--no-dep-run",
        "--output-zip", ocran_zip,
        "bin", "lib", "impulse_response", "controller_config", "vendor/steam"
      ])
      expect(ocran_call[:env]["BUNDLE_WITHOUT"]).to eq("development:test")
      expect(ocran_call[:chdir]).to eq(root)

      expect(archiver.extracts).to eq([[ocran_zip, File.join(root, "tmp", "ruby_rpg_build", "staged")]])

      gcc_call = runner.find_call(:run, "gcc", "-mwindows")
      expect(gcc_call).not_to be_nil
      expect(gcc_call[:cmd]).to include("-O2")

      launcher_c = File.read(File.join(root, "tmp", "ruby_rpg_build", "launcher.c"))
      expect(launcher_c).to include('L"Impulse Response"')
      expect(launcher_c).to include('swprintf(log_path, BUF, L"%ls\\\\impulse_response.log", exe_dir);')
      expect(launcher_c).to include('swprintf(script_w, BUF, L"%ls\\\\src\\\\bin\\\\run", exe_dir);')
      expect(launcher_c).to include('L"%ls\\\\gems;%ls\\\\lib\\\\ruby\\\\gems\\\\3.4.0"')
      expect(launcher_c).to include('char *argv[] = { "impulse_response", script, NULL };')

      staging = File.join(root, "tmp", "ruby_rpg_build", "staged")
      expect(File.file?(File.join(staging, "impulse_response.exe"))).to be(true)
      expect(File.file?(File.join(staging, "src", "bin", "run"))).to be(true)
      expect(File.read(File.join(staging, "VERSION.txt"))).to eq("20270101-120000\n")
      expect(File.read(File.join(staging, "steam_appid.txt"))).to eq("12345\n")
      expect(File.file?(File.join(staging, "bin", "x64-ucrt-ruby340.dll"))).to be(true)
      expect(archiver.creates).to eq([[staging, artifact]])
    end
  end

  it "omits steam_appid.txt by default and skips compile when there is no extension task" do
    with_project(config: config, files: files.reject { |path, _| path == "Rakefile" }) do |root|
      builder, runner, = run_build(root)
      builder.build

      staging = File.join(root, "tmp", "ruby_rpg_build", "staged")
      expect(File.exist?(File.join(staging, "steam_appid.txt"))).to be(false)
      expect(runner.find_call(:run, "rake", "compile")).to be_nil
    end
  end

  it "fails with a clear error when --include-steam-appid is requested but the file is missing" do
    with_project(config: config, files: files.reject { |path, _| path == "steam_appid.txt" }) do |root|
      builder, = run_build(root, include_steam_appid: true)

      expect { builder.build }
        .to raise_error(Engine::Build::Error, /steam_appid\.txt not found/)
    end
  end

  it "installs ocran and rake-compiler when they are not present" do
    with_project(config: config, files: files) do |root|
      runner = fake_runner(installed: false) do |call|
        if call[:type] == :run && call[:cmd].first == "gcc"
          exe = call[:cmd][call[:cmd].index("-o") + 1]
          FileUtils.mkdir_p(File.dirname(exe))
          File.write(exe, "MZ fake exe")
        end
      end
      builder, = run_build(root, runner: runner)
      builder.build

      install_commands = runner.commands(:run).select { |cmd| cmd.include?("install") }
      expect(install_commands).to include(array_including("rake-compiler", "--no-document"))
      expect(install_commands).to include(array_including("ocran", "--no-document"))
    end
  end

  it "fails clearly when ocran does not produce the entry script" do
    with_project(config: config, files: files) do |root|
      builder, _, archiver = run_build(root)
      allow(archiver).to receive(:extract) do |_zip, dest|
        FileUtils.mkdir_p(dest)
      end

      expect { builder.build }
        .to raise_error(Engine::Build::Error, /did not contain the entry script/)
    end
  end
end
