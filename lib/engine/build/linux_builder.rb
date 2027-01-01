# frozen_string_literal: true

require "fileutils"
require "shellwords"

module Engine
  module Build
    # Builds a Linux package from a relocatable Ruby compiled from source.
    # When linux_container is set the toolchain steps run inside that Docker
    # image (e.g. Steam Linux Runtime's sniper SDK) so binaries target its
    # glibc while the build tool itself can run on the host Ruby.
    class LinuxBuilder < Builder
      DOCKER_PACKAGES = %w[
        libyaml-dev libssl-dev zlib1g-dev libffi-dev libglew-dev libglfw3
      ].freeze

      def platform
        "linux"
      end

      def build
        container = project.linux_container
        if Host.windows? && container
          raise Error, "Building Linux packages inside Docker from Windows is not supported; run the build on Linux or macOS"
        end
        unless Host.linux? || container
          raise Error, "Linux packages must be built on Linux (or pass --linux-container IMAGE to build inside Docker)"
        end

        validate_project!
        log "Building #{project.name} #{version} for Linux"
        if container
          log "Toolchain container: #{container}"
        else
          log "Using native Linux toolchain (no container)"
        end

        stamp_version_file!
        run_toolchain!
        verify_toolchain!
        stage!
        package!
      end

      # The shell script that builds the relocatable Ruby, installs gems,
      # compiles extensions and collects shared libraries. Exposed for tests.
      def toolchain_script
        shq = ->(value) { Shellwords.escape(value.to_s) }
        container = !project.linux_container.nil?
        render_template("linux_toolchain.sh.erb", {
          root: project.root,
          ruby_version: project.ruby_version,
          ruby_series: project.ruby_series,
          container: container,
          packages: DOCKER_PACKAGES,
          compile: project.compile?,
          patterns: project.linux_libs,
          include_paths: project.ship_paths,
          uid: current_uid,
          gid: current_gid,
          shq: shq
        })
      end

      private

      def run_toolchain!
        script = toolchain_script
        FileUtils.mkdir_p(work_dir)
        File.write(File.join(work_dir, "linux_toolchain.sh"), script)

        log "Building relocatable Ruby #{project.ruby_version} and installing gems (first build can take several minutes)"
        if project.linux_container
          image = project.linux_container
          runner.run("docker", "run", "--rm",
                     "--entrypoint", "/bin/sh",
                     "-v", "#{project.root}:#{project.root}",
                     "-w", project.root,
                     "-e", "HOME=/tmp",
                     "-e", "DEBIAN_FRONTEND=noninteractive",
                     image,
                     "-c", script,
                     echo: false)
        else
          runner.run("sh", "-c", script, env: host_env, chdir: project.root, echo: false)
        end
      end

      def verify_toolchain!
        ruby_bin = File.join(dist_ruby, "bin", "ruby")
        unless File.file?(ruby_bin)
          raise Error, "Relocatable Ruby was not produced at #{ruby_bin}"
        end

        libs_dir = File.join(work_dir, "linux-libs")
        unless File.directory?(libs_dir)
          raise Error, "Linux shared libraries were not prepared at #{libs_dir}"
        end
      end

      def stage!
        clean_dir!(staging_dir)
        log "Staging package"
        copy_dir(dist_ruby, File.join(staging_dir, "ruby"))
        copy_includes!(staging_dir)

        libs_dest = File.join(staging_dir, "vendor", "linux")
        FileUtils.mkdir_p(libs_dest)
        Dir.children(File.join(work_dir, "linux-libs")).sort.each do |entry|
          FileUtils.cp_r(File.join(work_dir, "linux-libs", entry),
                         File.join(libs_dest, entry), preserve: true)
        end

        write_launcher!
        copy_steam_appid!(File.join(staging_dir, "steam_appid.txt"))
        write_version_txt!(staging_dir)
      end

      def write_launcher!
        launcher = File.join(staging_dir, "#{project.name}.sh")
        File.write(launcher, render_template("launcher_linux.sh.erb", {
          entry: project.entry,
          log_file: "#{project.name}.log"
        }))
        FileUtils.chmod(0o755, launcher)
        log "Wrote launcher #{project.name}.sh"
      end

      def package!
        FileUtils.mkdir_p(output_dir)
        FileUtils.rm_f(artifact_path)
        log "Packaging #{artifact_path}"
        runner.run("zip", "-qry", artifact_path, ".", chdir: staging_dir)
        log "Built #{artifact_path}"
        artifact_path
      end

      def current_uid
        Process.respond_to?(:uid) ? Process.uid : 0
      rescue StandardError
        0
      end

      def current_gid
        Process.respond_to?(:gid) ? Process.gid : 0
      rescue StandardError
        0
      end
    end
  end
end
