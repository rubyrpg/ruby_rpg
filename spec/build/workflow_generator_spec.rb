# frozen_string_literal: true

require "yaml"
require_relative "spec_helpers"

RSpec.describe Engine::Build::WorkflowGenerator do
  include BuildSpecHelpers

  let(:config) do
    <<~YAML
      name: impulse_response
      title: Impulse Response
      entry: bin/run
      include:
        - bin
        - my_game
      ruby_version: "3.4.4"
      libyaml_version: "0.2.5"
      openssl_version: "3.5.1"
      linux_container: registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest
    YAML
  end

  it "renders a workflow that builds every platform and attaches the packages to a release" do
    with_project(config: config, files: project_files) do |root|
      project = Engine::Build::Project.load(root: root)
      rendered = described_class.new(project).render

      expect { YAML.safe_load(rendered, aliases: true) }.not_to raise_error

      expect(rendered).to include('name: "Build Impulse Response Executables"')
      expect(rendered).to include("windows:")
      expect(rendered).not_to include("include_steam_appid")
      expect(rendered).not_to include("steam_appid")
      expect(rendered).to include("build-windows:")
      expect(rendered).to include("build-linux:")
      expect(rendered).to include("build-macos:")
      expect(rendered).to include("release:")
      expect(rendered).to include("ruby-version: '3.4'")
      expect(rendered).to include("--platform linux --linux-container \"registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest\"")
      expect(rendered).to include('run: bundle exec build --version "${{ needs.version.outputs.version }}"')
      expect(rendered).to include("path: dist/impulse_response-windows.zip")
      expect(rendered).to include("path: dist/impulse_response-linux.zip")
      expect(rendered).to include("path: dist/impulse_response-macos.zip")
      expect(rendered).to include("name: impulse_response-windows")
      expect(rendered).to include("pattern: impulse_response-*")
      expect(rendered).to include("ruby-rpg-macos-arm64-static-yaml0.2.5-ssl3.5.1")
      expect(rendered).to include("ruby-rpg-macos-arm64-ruby-3.4.4-yaml0.2.5-ssl3.5.1")
      expect(rendered).to include("ruby-rpg-linux-ruby-3.4.4-")
      expect(rendered).to include('name: "Impulse Response ${{ needs.version.outputs.version }}"')
      expect(rendered).to include("softprops/action-gh-release@v2")
    end
  end

  it "falls back to the Steam Linux Runtime SDK image when none is configured" do
    with_project(files: project_files) do |root|
      project = Engine::Build::Project.load(root: root)
      rendered = described_class.new(project).render

      expect(rendered).to include('--linux-container "registry.gitlab.steamos.cloud/steamrt/sniper/sdk:latest"')
      expect(rendered).to include("name: my_game-windows")
    end
  end

  it "escapes quotes and colons in the title and still emits valid YAML" do
    config_with_quotes = <<~YAML
      title: 'My "Game": Test'
      entry: bin/run
    YAML
    with_project(config: config_with_quotes, files: project_files) do |root|
      project = Engine::Build::Project.load(root: root)
      rendered = described_class.new(project).render

      expect { YAML.safe_load(rendered, aliases: true) }.not_to raise_error
      expect(rendered).to include('name: "Build My \"Game\": Test Executables"')
    end
  end

  it "writes the workflow and refuses to overwrite unless forced" do
    with_project(config: config, files: project_files) do |root|
      project = Engine::Build::Project.load(root: root)
      generator = described_class.new(project)
      output = File.join(root, ".github", "workflows", "build.yml")

      expect(generator.generate(output)).to eq(output)
      expect(File.file?(output)).to be(true)
      expect { generator.generate(output) }.to raise_error(Engine::Build::Error, /already exists/)
      expect(generator.generate(output, force: true)).to eq(output)
    end
  end
end
