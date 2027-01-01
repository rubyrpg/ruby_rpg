# frozen_string_literal: true

require "fileutils"

module Engine
  module Build
    # Builds a macOS .app bundle backed by a relocatable Ruby compiled against
    # static libyaml and OpenSSL (no Homebrew runtime dependencies), then zips
    # it with ditto. Only arm64 Macs are supported, matching ruby_rpg's vendored
    # GLFW dylib.
    class MacOSBuilder < Builder
      def platform
        "macos"
      end

      def build
        unless Host.macos?
          raise Error, "macOS packages must be built on macOS"
        end
        unless Host.cpu_arch == "arm64"
          raise Error, "macOS builds require Apple Silicon (arm64); this host is #{Host.cpu_arch}"
        end

        validate_project!
        log "Building #{project.name} #{version} for macOS"
        stamp_version_file!
        ensure_ruby_base!
        prepare_dist_ruby!
        target_install_gems!
        target_compile_extensions!
        verify_no_homebrew!
        stage!
        codesign!
        package!
      end

      private

      def static_deps
        File.join(work_dir, "static-deps")
      end

      def app_path
        File.join(staging_dir, "#{project.title}.app")
      end

      def ruby_base_stamp
        File.join(work_dir, "ruby-base.stamp")
      end

      def ruby_base_stamp_content
        "ruby=#{project.ruby_version} libyaml=#{project.libyaml_version} openssl=#{project.openssl_version}"
      end

      def ensure_ruby_base!
        ruby_bin = File.join(ruby_base, "bin", "ruby")
        if File.file?(ruby_bin)
          stamp_ok = !File.file?(ruby_base_stamp) || File.read(ruby_base_stamp).strip == ruby_base_stamp_content
          version_output = runner.capture?(ruby_bin, "-v")
          if stamp_ok && version_output && version_output.include?("ruby #{project.ruby_version} ")
            return
          end

          log "Cached Ruby at #{ruby_base} does not match the configured toolchain; rebuilding"
        end

        ensure_static_deps!
        build_ruby!
        File.write(ruby_base_stamp, "#{ruby_base_stamp_content}\n")
      end

      def ensure_static_deps!
        FileUtils.mkdir_p(static_deps)
        build_libyaml! unless File.file?(File.join(static_deps, "lib", "libyaml.a"))
        build_openssl! unless File.file?(File.join(static_deps, "lib", "libssl.a"))
      end

      def build_libyaml!
        version = project.libyaml_version
        archive = File.join(work_dir, "yaml-#{version}.tar.gz")
        src = File.join(work_dir, "yaml-#{version}")
        log "Building static libyaml #{version}"
        download_file("https://github.com/yaml/libyaml/releases/download/#{version}/yaml-#{version}.tar.gz", archive)
        FileUtils.rm_rf(src)
        runner.run("tar", "xzf", archive, "-C", work_dir)
        runner.run("./configure", "--disable-shared", "--prefix=#{static_deps}", chdir: src)
        runner.run("make", "-j#{cpu_count}", chdir: src)
        runner.run("make", "install", chdir: src)
        unless File.file?(File.join(static_deps, "lib", "libyaml.a"))
          raise Error, "libyaml build did not produce #{File.join(static_deps, 'lib', 'libyaml.a')}"
        end
      end

      def build_openssl!
        version = project.openssl_version
        archive = File.join(work_dir, "openssl-#{version}.tar.gz")
        src = File.join(work_dir, "openssl-#{version}")
        log "Building static OpenSSL #{version}"
        download_file("https://github.com/openssl/openssl/releases/download/openssl-#{version}/openssl-#{version}.tar.gz", archive)
        FileUtils.rm_rf(src)
        runner.run("tar", "xzf", archive, "-C", work_dir)
        runner.run("./Configure", "darwin64-arm64-cc", "no-shared", "no-tests",
                   "--prefix=#{static_deps}", "--libdir=lib", chdir: src)
        runner.run("make", "-j#{cpu_count}", chdir: src)
        runner.run("make", "install_sw", chdir: src)
        unless File.file?(File.join(static_deps, "lib", "libssl.a"))
          raise Error, "OpenSSL build did not produce #{File.join(static_deps, 'lib', 'libssl.a')}"
        end
      end

      def build_ruby!
        version = project.ruby_version
        archive = File.join(work_dir, "ruby-#{version}.tar.gz")
        src = File.join(work_dir, "ruby-#{version}")
        log "Building relocatable Ruby #{version} (this can take several minutes)"
        download_file("https://cache.ruby-lang.org/pub/ruby/#{project.ruby_series}/ruby-#{version}.tar.gz", archive)
        FileUtils.rm_rf(src)
        FileUtils.rm_rf(ruby_base)
        runner.run("tar", "xzf", archive, "-C", work_dir)
        runner.run("./configure",
                   "--prefix=#{ruby_base}",
                   "--enable-load-relative",
                   "--disable-install-doc",
                   "--without-gmp",
                   "--with-openssl-dir=#{static_deps}",
                   "--with-libyaml-dir=#{static_deps}",
                   chdir: src)
        runner.run("make", "-j#{cpu_count}", chdir: src)
        runner.run("make", "install", chdir: src)
        unless File.file?(File.join(ruby_base, "bin", "ruby"))
          raise Error, "Ruby build did not produce #{File.join(ruby_base, 'bin', 'ruby')}"
        end
      end

      def download_file(url, dest)
        return if File.file?(dest) && File.size(dest) > 0

        log "Downloading #{url}"
        FileUtils.rm_f(dest)
        runner.run("curl", "-fsSL", "-o", dest, url)
      end

      def prepare_dist_ruby!
        FileUtils.rm_rf(dist_ruby)
        copy_dir(ruby_base, dist_ruby)
        unless File.file?(File.join(dist_ruby, "bin", "ruby"))
          raise Error, "Bundled Ruby is missing from #{dist_ruby}"
        end
      end

      def target_install_gems!
        log "Installing gems (without development, test)"
        runner.run(target_ruby, "-S", "bundle", "install", env: target_env, chdir: project.root)
      end

      def target_compile_extensions!
        return unless project.compile?

        log "Compiling C extensions"
        runner.run(target_ruby, "-S", "gem", "install", "rake-compiler", "--no-document",
                   env: target_env, chdir: project.root)
        runner.run(target_ruby, "-S", "rake", "compile", env: target_env, chdir: project.root)
      end

      def verify_no_homebrew!
        files = Dir.glob(File.join(dist_ruby, "**", "*.{bundle,dylib}"))
        return if files.empty?

        log "Checking bundled libraries for Homebrew references"
        offending = []
        files.each_slice(100) do |batch|
          output = runner.capture("otool", "-L", *batch, echo: false)
          output.each_line do |line|
            if line.include?("/opt/homebrew")
              offending << line.strip
              break
            end
          end
          break unless offending.empty?
        end
        return if offending.empty?

        raise Error, "Homebrew dylib references found in the bundled Ruby:\n  #{offending.first}\n" \
                     "Build libyaml/OpenSSL statically and rebuild tmp/ruby_rpg_build/ruby-base."
      end

      def stage!
        clean_dir!(staging_dir)
        log "Staging app bundle"
        contents = File.join(app_path, "Contents")
        macos_dir = File.join(contents, "MacOS")
        resources = File.join(contents, "Resources")
        FileUtils.mkdir_p(macos_dir)
        FileUtils.mkdir_p(resources)

        File.write(File.join(contents, "Info.plist"), render_info_plist)

        launcher = File.join(macos_dir, project.name)
        File.write(launcher, render_template("launcher_macos.sh.erb", {
          entry: project.entry,
          log_file: "#{project.name}.log"
        }))
        FileUtils.chmod(0o755, launcher)

        copy_dir(dist_ruby, File.join(resources, "ruby"))
        copy_includes!(resources)
        copy_steam_appid!(File.join(resources, "steam_appid.txt"))
        write_version_txt!(resources)
      end

      def render_info_plist
        render_template("Info.plist.erb", {
          title: xml_escape(project.title),
          bundle_id: xml_escape(project.bundle_id),
          name: xml_escape(project.name),
          version: xml_escape(project.macos_version),
          min_system_version: xml_escape(project.macos_min_version)
        })
      end

      def codesign!
        log "Codesigning app bundle (ad hoc)"
        runner.run("codesign", "--force", "--deep", "-s", "-", app_path)
      end

      def package!
        FileUtils.mkdir_p(output_dir)
        FileUtils.rm_f(artifact_path)
        log "Packaging #{artifact_path}"
        runner.run("ditto", "-c", "-k", "--keepParent", app_path, artifact_path)
        log "Built #{artifact_path}"
        artifact_path
      end
    end
  end
end
