# frozen_string_literal: true

require "json"

version_path = File.join(__dir__, "version.txt")
version = File.exist?(version_path) ? File.read(version_path).strip : "unversioned"

puts "BUILD_E2E_OK #{JSON.generate(native: FixtureExt.message, version: version, ruby: RUBY_VERSION)}"
