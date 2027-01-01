# frozen_string_literal: true

require "fileutils"
require "shellwords"
require "stringio"
require "tmpdir"

require_relative "../../lib/engine/build"

# Records commands instead of executing them; a handler can emulate side
# effects (creating files, returning captured output, ...).
class BuildFakeRunner
  attr_reader :calls

  def initialize(handler = nil, &block)
    @handler = handler || block
    @calls = []
  end

  def run(*cmd, env: {}, chdir: nil, echo: true)
    call = { type: :run, cmd: strings(cmd), env: env, chdir: chdir&.to_s, echo: echo }
    @calls << call
    result = @handler&.call(call)
    if result == false
      raise Engine::Build::CommandError.new(call[:cmd].shelljoin, 1)
    end
    true
  end

  def capture(*cmd, env: {}, chdir: nil, echo: true)
    call = { type: :capture, cmd: strings(cmd), env: env, chdir: chdir&.to_s, echo: echo }
    @calls << call
    result = @handler&.call(call)
    raise Engine::Build::CommandError.new(call[:cmd].shelljoin, 1) if result == false

    result.to_s
  end

  def capture?(*cmd, env: {}, chdir: nil, echo: true)
    call = { type: :capture?, cmd: strings(cmd), env: env, chdir: chdir&.to_s, echo: echo }
    @calls << call
    result = @handler&.call(call)
    return nil if result == false || result.nil?

    result.to_s
  end

  def commands(type = nil)
    list = type ? @calls.select { |c| c[:type] == type } : @calls
    list.map { |c| c[:cmd] }
  end

  def find_call(type, *fragments)
    @calls.find do |call|
      call[:type] == type && fragments.all? { |f| call[:cmd].include?(f) }
    end
  end

  private

  def strings(cmd)
    cmd.flatten.map(&:to_s)
  end
end

class BuildFakeArchiver
  attr_reader :extracts, :creates

  def initialize(entry: "bin/run")
    @entry = entry
    @extracts = []
    @creates = []
  end

  def extract(zip_path, dest_dir)
    @extracts << [zip_path, dest_dir]
    entry_dir = File.join(dest_dir, "src", File.dirname(@entry))
    FileUtils.mkdir_p(entry_dir)
    File.write(File.join(dest_dir, "src", @entry), "# entry\n")
    FileUtils.mkdir_p(File.join(dest_dir, "bin"))
    File.write(File.join(dest_dir, "bin", "x64-ucrt-ruby340.dll"), "dll")
    FileUtils.mkdir_p(File.join(dest_dir, "lib", "ruby", "gems", "3.4.0"))
  end

  def create(src_dir, zip_path)
    @creates << [src_dir, zip_path]
    FileUtils.mkdir_p(File.dirname(zip_path))
    File.write(zip_path, "zip placeholder")
  end
end

module BuildSpecHelpers
  def with_project(config: nil, files: {})
    Dir.mktmpdir("ruby_rpg_build_spec") do |dir|
      root = File.join(dir, "my_game")
      FileUtils.mkdir_p(root)
      File.write(File.join(root, "Gemfile"), "source 'https://rubygems.org'\ngem 'ruby_rpg'\n")
      files.each do |relative, content|
        path = File.join(root, relative)
        if content == :dir
          FileUtils.mkdir_p(path)
        else
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, content)
        end
      end
      File.write(File.join(root, "ruby_rpg.yml"), config) if config
      yield root
    end
  end

  def project_files
    {
      "bin/run" => "#!ruby\nexit\n",
      "my_game/main.rb" => "puts 'hello'\n",
      "assets/data.txt" => "asset\n"
    }
  end

  # Minimal fake runner: "gem list -i" succeeds and `ruby -v` reports 3.4.4.
  def fake_runner(capture_output: "", installed: true, &extra)
    runner = BuildFakeRunner.new do |call|
      case call[:type]
      when :capture?
        if call[:cmd].include?("list") && call[:cmd].include?("-i")
          installed ? "true\n" : "false\n"
        elsif call[:cmd].include?("-v") && call[:cmd].first.end_with?("ruby", "ruby.exe")
          "ruby 3.4.4 (2025-09-16 revision 1) [arm64-darwin24]\n"
        end
      when :capture
        capture_output
      end
    end

    if extra
      original = runner.instance_variable_get(:@handler)
      runner.instance_variable_set(:@handler, lambda do |call|
        extra.call(call) || original&.call(call)
      end)
    end

    runner
  end

  def out
    @out ||= StringIO.new
  end
end
