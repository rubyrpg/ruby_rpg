# frozen_string_literal: true

require "fileutils"

module Engine
  module Build
    # Creates and extracts zip archives on Windows. Prefers 7-Zip (present on
    # GitHub's Windows runners) and falls back to PowerShell's archive cmdlets.
    class WindowsArchiver
      attr_reader :runner

      def initialize(runner)
        @runner = runner
      end

      def extract(zip_path, dest_dir)
        FileUtils.mkdir_p(dest_dir)
        if seven_zip
          runner.run(seven_zip, "x", "-y", "-o#{File.expand_path(dest_dir)}", File.expand_path(zip_path))
        else
          archive = ps_quote(File.expand_path(zip_path))
          destination = ps_quote(File.expand_path(dest_dir))
          runner.run("powershell", "-NoProfile", "-NonInteractive", "-Command",
                     "Expand-Archive -LiteralPath '#{archive}' -DestinationPath '#{destination}' -Force")
        end
      end

      def create(src_dir, zip_path)
        zip = File.expand_path(zip_path)
        FileUtils.mkdir_p(File.dirname(zip))
        FileUtils.rm_f(zip)
        if seven_zip
          runner.run(seven_zip, "a", "-tzip", "-y", zip, ".", chdir: src_dir)
        else
          destination = ps_quote(zip)
          runner.run("powershell", "-NoProfile", "-NonInteractive", "-Command",
                     "Compress-Archive -Path (Join-Path (Get-Location) '*') -DestinationPath '#{destination}' -Force",
                     chdir: src_dir)
        end
        zip
      end

      def seven_zip
        return @seven_zip if defined?(@seven_zip)

        @seven_zip = find_seven_zip
      end

      private

      def find_seven_zip
        roots = [
          ENV["ProgramFiles"],
          ENV["ProgramFiles(x86)"],
          "C:/Program Files",
          "C:/Program Files (x86)"
        ].compact.uniq
        roots.each do |root|
          candidate = File.join(root, "7-Zip", "7z.exe")
          return candidate if File.file?(candidate)
        end

        ENV["PATH"].to_s.split(File::PATH_SEPARATOR).each do |dir|
          %w[7z.exe 7z].each do |name|
            candidate = File.join(dir, name)
            return candidate if File.file?(candidate)
          end
        end
        nil
      end

      def ps_quote(path)
        path.to_s.gsub("'", "''")
      end
    end
  end
end
