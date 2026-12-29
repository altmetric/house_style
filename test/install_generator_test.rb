require 'minitest/autorun'
require 'rails'
require 'tmpdir'
require 'yaml'
require_relative '../lib/generators/house_style/install_generator'

class InstallGeneratorTest < Minitest::Test
  def setup
    @root = Pathname.new(Dir.mktmpdir)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_new_files_use_the_templates
    install

    assert_equal template('rubocop.yml'), config.read
    assert_equal template('rspec_rubocop.yml'), config('spec').read
    refute config('db/migrate').exist?
    refute config('features').exist?

    @root.join('db/migrate').mkpath
    @root.join('features').mkpath
    install

    assert_equal template('db_migrate_rubocop.yml'), config('db/migrate').read
    assert_equal template('features_rubocop.yml'), config('features').read
  end

  def test_preserves_local_rules_and_comments_on_repeated_installs
    local = <<~YAML
      # Keep our existing exclusions
      inherit_from: .rubocop_todo.yml
      Layout/LineLength:
        Max: 100 # Local override
    YAML
    config.write("---\n#{local}")
    install('--force')
    updated = config.read

    assert_includes updated, '# Keep our existing exclusions'
    assert_includes updated, 'Max: 100 # Local override'
    assert_equal YAML.safe_load(template('rubocop.yml')).merge(YAML.safe_load(local)), YAML.safe_load(updated)
    install
    assert_equal updated, config.read
  end

  def test_merges_existing_gems_and_plugins_without_duplicate_keys
    config.write(<<~YAML)
      inherit_gem:
        other_style: config.yml
      plugins:
        - rubocop-rspec
        - rubocop-rails
    YAML
    install
    updated = config.read
    settings = YAML.safe_load(updated)

    assert_equal({ 'other_style' => 'config.yml', 'house_style' => 'rails/rubocop.yml' }, settings['inherit_gem'])
    assert_equal %w[other_style house_style], settings['inherit_gem'].keys
    assert_equal %w[rubocop-capybara rubocop-factory_bot rubocop-rails rubocop-rspec], settings['plugins'].sort
    assert_equal 1, updated.scan(/^inherit_gem:/).size
    assert_equal 1, updated.scan(/^plugins:/).size
    install
    assert_equal updated, config.read
  end

  def test_preserves_nested_inheritance
    %w[spec db/migrate features].each { |dir| config(dir).dirname.mkpath }
    config('spec').write("inherit_gem:\n  house_style: ruby/rubocop.yml\n")
    config('db/migrate').write("inherit_from: local.yml\n")
    config('features').write("inherit_from: [../.rubocop.yml, local.yml]\n")
    install
    install

    spec_settings = YAML.safe_load(config('spec').read)
    assert_equal %w[rspec/rubocop.yml ruby/rubocop.yml], spec_settings.dig('inherit_gem', 'house_style')
    assert_equal %w[../../.rubocop.yml local.yml], YAML.safe_load(config('db/migrate').read)['inherit_from']
    assert_equal %w[../.rubocop.yml local.yml], YAML.safe_load(config('features').read)['inherit_from']
    assert_equal 'rails/db_migrate.yml', YAML.safe_load(config('db/migrate').read).dig('inherit_gem', 'house_style')
    assert_equal 'features/rubocop.yml', YAML.safe_load(config('features').read).dig('inherit_gem', 'house_style')
  end

  def test_pretend_and_skip_leave_existing_files_alone
    config.write("AllCops:\n  NewCops: disable\n")
    original = config.read

    install('--pretend')
    assert_equal original, config.read
    refute config('spec').exist?
    install('--skip')
    assert_equal original, config.read
  end

  def test_revoke_only_removes_unmodified_templates
    config.write("inherit_from: .rubocop_todo.yml\n")
    install
    updated = config.read
    install(behavior: :revoke)

    assert_equal updated, config.read
    refute config('spec').exist?
  end

  def test_flow_mappings_and_plugin_options
    config.write(<<~YAML)
      inherit_gem: {other_style: config.yml}
      plugins:
        - rubocop-rspec:
            enabled: false
    YAML
    install
    install
    settings = YAML.safe_load(config.read)

    assert_equal %w[other_style house_style], settings['inherit_gem'].keys
    assert_equal 3, settings['plugins'].size
    assert_includes settings['plugins'], { 'rubocop-rspec' => { 'enabled' => false } }
  end

  def test_invalid_yaml_is_not_replaced
    original = "inherit_gem: [\n"
    config.write(original)
    generator = HouseStyle::InstallGenerator.new([], { force: true }, destination_root: @root.to_s)

    assert_raises(Rails::Generators::Error) { generator.create_root_rubocop_yml }
    assert_equal original, config.read
  end

  def test_document_marker_and_comments_without_a_final_newline
    config.write("---\n# Project defaults")
    install
    updated = config.read

    assert_includes updated, "# Project defaults\n"
    assert_equal YAML.safe_load(template('rubocop.yml')), YAML.safe_load(updated)
    install
    assert_equal updated, config.read
  end

  private

  def install(*options, behavior: :invoke)
    HouseStyle::InstallGenerator.start(options + ['--quiet'], destination_root: @root.to_s, behavior: behavior)
  end

  def config(directory = '.')
    @root.join(directory, '.rubocop.yml')
  end

  def template(name)
    File.read(File.join(HouseStyle::InstallGenerator.source_root, name))
  end
end
