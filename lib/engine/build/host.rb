# frozen_string_literal: true

require "rbconfig"

module Engine
  module Build
    # Detects the machine the build tool is running on.
    module Host
      module_function

      def platform
        host_os = RbConfig::CONFIG["host_os"]
        case host_os
        when /mswin|mingw|cygwin/ then :windows
        when /darwin/ then :macos
        when /linux/ then :linux
        else
          raise Error, "Unsupported host OS: #{host_os}"
        end
      end

      def windows?
        platform == :windows
      end

      def macos?
        platform == :macos
      end

      def linux?
        platform == :linux
      end

      def cpu_arch
        RbConfig::CONFIG["host_cpu"]
      end

      def ruby_abi
        RbConfig::CONFIG["ruby_version"]
      end
    end
  end
end
