require 'json'
require 'yaml'

module HouseStyle
  # Edit only the template's keys. Loading and dumping the entire application
  # config would discard comments and could change the types of local settings.
  class RubocopConfig
    def initialize(source)
      @source = source
      @lines = source.lines
      @newline = source.include?("\r\n") ? "\r\n" : "\n"
    end

    def with_defaults(template)
      documents = YAML.parse_stream(@source).children
      return template + @source if documents.empty?
      fail ArgumentError, 'expected a single YAML document' unless documents.one?

      @root = documents.first.root
      if @root.scalar? && @root.plain && @root.value.empty?
        insert_lines(@root.start_line, template)
      else
        merge_mapping(@root, YAML.safe_load(template))
      end
      result = @lines.join
      YAML.parse(result)
      result
    end

    private

    def merge_mapping(node, defaults)
      fail ArgumentError, 'expected a YAML mapping' unless node.mapping? && !node.anchor

      missing = defaults.dup
      # Work backwards so edits don't move the start of the next value.
      node.children.each_slice(2).to_a.reverse_each do |key, value|
        next unless key.scalar? && defaults.key?(key.value)
        fail ArgumentError, "duplicate #{key.value} key" unless missing.key?(key.value)

        setting = missing.delete(key.value)
        if value.scalar? && value.plain && value.value.empty?
          @lines[value.start_line].insert(value.start_column, " #{JSON.generate(setting)}")
        elsif setting.is_a?(Hash)
          merge_mapping(value, setting)
        else
          merge_list(value, Array(setting))
        end
      end
      insert_defaults(node, missing) unless missing.empty?
    end

    def merge_list(node, defaults)
      fail ArgumentError, 'cannot update an anchored list' if node.anchor

      if node.scalar? && node.start_line == node.end_line
        missing = defaults - [node.value]
        return if missing.empty?

        @lines[node.start_line][node.start_column...node.end_column] = JSON.generate(missing + [node.value])
      elsif node.sequence?
        # A plugin can also be a mapping with its own options.
        existing = node.children.map do |item|
          key = item.mapping? ? item.children.first : item
          fail ArgumentError, 'expected a plugin name or path' unless key&.scalar?

          key.value
        end
        missing = defaults - existing
        insert_defaults(node, missing) unless missing.empty?
      else
        fail ArgumentError, 'expected a path or list of paths'
      end
    end

    def insert_defaults(node, values)
      # RuboCop prepends each gem to inherit_from. Put house_style last in
      # inherit_gem so the application's existing gems take precedence.
      append = node.mapping? && node != @root
      if node.style == Psych::Nodes::Mapping::FLOW
        entries = JSON.generate(values)[1...-1]
        if append && !node.children.empty?
          last = node.children.last
          @lines[last.end_line].insert(last.end_column, ", #{entries}")
        else
          entries += ', ' unless node.children.empty?
          @lines[node.start_line].insert(node.start_column + 1, entries)
        end
      else
        indent = ' ' * node.start_column
        entries = YAML.dump(values).lines.drop(1).map { |entry| indent + entry.chomp + @newline }
        insert_lines(append ? node.end_line : node.start_line, entries.join)
      end
    end

    def insert_lines(index, text)
      @lines[index - 1] += @newline if index.positive? && !@lines[index - 1].end_with?("\n")
      @lines.insert(index, text)
    end
  end
end
