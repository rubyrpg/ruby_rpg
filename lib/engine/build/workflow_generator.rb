# frozen_string_literal: true

require "digest"
require "erb"
require "fileutils"

module Engine
  module Build
    # Renders a GitHub Actions workflow that runs the build tool on Windows,
    # Linux (inside the Steam Linux Runtime SDK container) and macOS, then
    # attaches the resulting packages to a single release.
    class WorkflowGenerator
      def initialize(project)
        @project = project
      end

      def generate(output_path, force: false)
        output_path = File.expand_path(output_path)
        if File.exist?(output_path) && !force
          raise Error, "#{output_path} already exists (pass --force to overwrite)"
        end

        FileUtils.mkdir_p(File.dirname(output_path))
        File.write(output_path, render)
        output_path
      end

      def render
        template_path = File.expand_path(File.join("templates", "build_workflow.yml.erb"), __dir__)
        ERB.new(File.read(template_path), trim_mode: "-").result_with_hash(locals)
      end

      private

      def locals
        image = @project.workflow_linux_container
        libyaml = @project.libyaml_version
        openssl = @project.openssl_version

        {
          name: @project.name,
          title_yaml: yaml_escape(@project.title),
          ruby_minor: @project.ruby_version.split(".")[0, 2].join("."),
          linux_container: image.tr('"', ""),
          linux_cache_key: "ruby-rpg-linux-ruby-#{@project.ruby_version}-#{Digest::SHA256.hexdigest(image)[0, 12]}",
          macos_static_cache_key: "ruby-rpg-macos-arm64-static-yaml#{libyaml}-ssl#{openssl}",
          macos_cache_key: "ruby-rpg-macos-arm64-ruby-#{@project.ruby_version}-yaml#{libyaml}-ssl#{openssl}"
        }
      end

      def yaml_escape(string)
        string.to_s.gsub(/[\\"\n\r\t]/) do |char|
          case char
          when "\\" then "\\\\"
          when "\"" then "\\\""
          when "\n" then "\\n"
          when "\r" then "\\r"
          when "\t" then "\\t"
          end
        end
      end
    end
  end
end
