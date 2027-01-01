# frozen_string_literal: true

require "rbconfig"

module Engine
  module Build
    # Builds a Windows package: ocran bundles the app and host Ruby into a zip,
    # a small native launcher exe is compiled next to it, and the result is
    # repackaged as <name>-windows.zip.
    class WindowsBuilder < Builder
      def initialize(project, runner: Runner.new, out: $stdout, version:, output_dir: nil, archiver: nil)
        super(project, runner: runner, out: out, version: version, output_dir: output_dir)
        @archiver = archiver || WindowsArchiver.new(runner)
      end

      def platform
        "windows"
      end

      def build
        unless Host.windows?
          raise Error, "Windows packages must be built on Windows"
        end

        validate_project!
        log "Building #{project.name} #{version} for Windows"

        stamp_version_file!
        bundle_install_host!
        compile_extensions_host!
        ensure_host_gem!("ocran")

        clean_dir!(work_dir)
        ocran_zip = File.join(work_dir, "#{project.name}-ocran.zip")
        run_ocran!(ocran_zip)
        extract_ocran!(ocran_zip)
        compile_launcher!
        copy_steam_appid!(File.join(staging_dir, "steam_appid.txt"))
        write_version_txt!(staging_dir)
        package!
      end

      private

      def run_ocran!(ocran_zip)
        log "Running ocran"
        args = [
          project.entry,
          "--gemfile", "Gemfile",
          "--add-all-core",
          "--gem-full",
          "--no-dep-run",
          "--output-zip", ocran_zip,
          *project.ocran_extra_paths
        ]
        runner.run(RbConfig.ruby, "-S", "ocran", *args, env: bundle_env, chdir: project.root)
      end

      def extract_ocran!(ocran_zip)
        clean_dir!(staging_dir)
        log "Unpacking ocran output"
        @archiver.extract(ocran_zip, staging_dir)
        expected_entry = File.join(staging_dir, "src", project.entry)
        unless File.file?(expected_entry)
          raise Error, "ocran output did not contain the entry script (expected #{expected_entry})"
        end
      end

      def compile_launcher!
        log "Compiling native launcher"
        launcher_c = File.join(work_dir, "launcher.c")
        File.write(launcher_c, render_launcher_c)
        exe_path = File.join(staging_dir, "#{project.name}.exe")
        runner.run("gcc", "-mwindows", "-O2", launcher_c, "-o", exe_path,
                   env: compiler_env, chdir: work_dir)
        unless File.file?(exe_path)
          raise Error, "gcc did not produce #{exe_path}"
        end
      end

      # RubyInstaller's Devkit ships gcc under the Ruby prefix but does not
      # always put it on PATH, so add those directories when they exist.
      def compiler_env
        prefix = RbConfig::CONFIG["prefix"]
        devkit_dirs = %w[msys64/ucrt64/bin msys64/mingw64/bin]
                       .map { |dir| File.expand_path(dir, prefix) }
                       .select { |dir| File.directory?(dir) }
        return host_env if devkit_dirs.empty?

        host_env("PATH" => (devkit_dirs + [ENV["PATH"]]).compact.join(File::PATH_SEPARATOR))
      end

      def render_launcher_c
        entry_win = "src\\#{project.entry.tr('/', '\\')}"
        render_template("launcher.c.erb", {
          name: c_escape(project.name),
          title: c_escape(project.title),
          title_comment: project.title.gsub("*/", "* /"),
          log_file: c_escape("#{project.name}.log"),
          entry_win: c_escape(entry_win),
          ruby_abi: c_escape(Host.ruby_abi)
        })
      end

      def package!
        FileUtils.mkdir_p(output_dir)
        FileUtils.rm_f(artifact_path)
        log "Packaging #{artifact_path}"
        @archiver.create(staging_dir, artifact_path)
        log "Built #{artifact_path}"
        artifact_path
      end
    end
  end
end
