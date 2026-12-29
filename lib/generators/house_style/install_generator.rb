require 'rails/generators'
require 'rails/generators/base'
require_relative 'rubocop_config'

module HouseStyle
  class InstallGenerator < Rails::Generators::Base
    def self.source_root
      @source_root ||= File.expand_path(File.join(File.dirname(__FILE__), 'templates'))
    end

    def create_root_rubocop_yml
      install_config 'rubocop.yml', '.rubocop.yml'
    end

    def create_rspec_rubocop_yml
      install_config 'rspec_rubocop.yml', 'spec/.rubocop.yml'
    end

    def create_db_migrate_rubocop_yml
      install_config 'db_migrate_rubocop.yml', 'db/migrate/.rubocop.yml' if Dir.exist?(db_path)
    end

    def create_features_rubocop_yml
      install_config 'features_rubocop.yml', 'features/.rubocop.yml' if Dir.exist?(features_path)
    end

    private

    def install_config(source, destination)
      path = File.join(destination_root, destination)
      return template(source, destination) unless File.file?(path)

      defaults = File.read(find_in_source_paths(source))
      current = File.read(path, mode: 'rb:UTF-8')
      # Preserve Rails' normal revoke behavior only for an unmodified template.
      return template(source, destination) if current == defaults
      return if behavior == :revoke || options[:skip]

      updated = RubocopConfig.new(current).with_defaults(defaults)
      create_file destination, updated, force: true
    rescue Psych::Exception, ArgumentError => e
      raise Rails::Generators::Error, "Cannot update #{destination}: #{e.message}"
    end

    def db_path
      File.join(destination_root, 'db', 'migrate')
    end

    def features_path
      File.join(destination_root, 'features')
    end
  end
end
