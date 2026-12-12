# frozen_string_literal: true

require 'yaml'

module Setup
  # Seeds the home location's visit information blocks from the active site
  # theme's sites/<slug>/visit_blocks.yml: a YAML list, in display order, of
  # entries with a `title:`, an optional `kind:` (`text` by default,
  # `seating_policy`, `digital_ticket` or `non_digital_ticket`), for text,
  # digital ticket and non-digital ticket entries a markdown `body:`, and an
  # optional `venues:` list of the home location's venue names the block is
  # limited to (all of its venues when absent).
  #
  # A one-time load, not a sync: once the home location has any blocks they are
  # edited in the admin screens, so this never overwrites them. The whole file is
  # validated before anything is created, and the blocks are created in one
  # transaction, so a bad file leaves the database untouched.
  #
  # Needs a booted app (the rake task depends on :environment).
  class VisitBlocks
    FILENAME = 'visit_blocks.yml'
    # Kinds whose entries need a markdown body.
    BODY_KINDS = [VisitBlock::TEXT, VisitBlock::DIGITAL_TICKET, VisitBlock::NON_DIGITAL_TICKET].freeze

    # Raised for conditions the operator has to fix. The rake task turns these
    # into `abort`, so the message is all they see.
    class Error < StandardError; end

    # +slug+ defaults to the configured site_theme; pass one to load another
    # theme's file (or nil to exercise the "no theme" path in specs).
    def initialize(slug: :configured, out: $stdout)
      @slug = slug
      @out = out
    end

    # Returns :created or :skipped.
    def run
      entries = load_entries
      location = home_location

      if location.visit_blocks.exists?
        say "  exists   #{location.standalone_name} already has visit blocks (left unchanged)"
        return :skipped
      end

      create_blocks(location, entries)
      say "setup:visit_blocks: created #{entries.size} visit #{entries.size == 1 ? 'block' : 'blocks'} " \
          "for #{location.name_in_sentence} from #{relative(file)}."
      :created
    end

    private

    def theme
      @theme ||= begin
        value = @slug == :configured ? SiteTheme.slug : @slug
        raise Error, 'no site theme is configured — set `site_theme:` in config/server.yml.' if value.blank?

        SiteTheme.validate!(value)
      end
    rescue SiteTheme::InvalidSlug => e
      raise Error, e.message
    end

    def file
      @file ||= SiteTheme.root(theme).join(FILENAME)
    end

    def home_location
      Location.home || raise(Error, 'there is no home location yet — create one under Locations in the ' \
                                    'admin screens (or run `rake setup:wizard`), then run this again.')
    end

    def load_entries
      raise Error, "the #{theme} theme has no #{relative(file)}." unless file.file?

      entries = YAML.safe_load_file(file)
      raise Error, "#{relative(file)} must be a YAML list of visit blocks." unless entries.is_a?(Array)

      entries.each.with_index(1) { |entry, number| validate_entry!(entry, number) }
      entries
    rescue Psych::SyntaxError => e
      raise Error, "#{relative(file)} is not valid YAML: #{e.problem} at line #{e.line}."
    end

    def validate_entry!(entry, number)
      raise Error, "entry #{number} in #{relative(file)} must be a mapping with a title." unless entry.is_a?(Hash)
      raise Error, "entry #{number} in #{relative(file)} has no title." if entry['title'].to_s.strip.empty?

      kind = kind_of(entry)
      unless VisitBlock::VISIT_BLOCK_KINDS.include?(kind)
        raise Error, "entry #{number} (#{entry['title']}) in #{relative(file)} has unknown kind #{kind.inspect}; " \
                     "use one of #{VisitBlock::VISIT_BLOCK_KINDS.join(', ')}."
      end
      unless entry['venues'].nil? || entry['venues'].is_a?(Array)
        raise Error, "entry #{number} (#{entry['title']}) in #{relative(file)} must list its venues as a YAML list."
      end
      return unless BODY_KINDS.include?(kind) && entry['body'].to_s.strip.empty?

      raise Error, "entry #{number} (#{entry['title']}) in #{relative(file)} is a #{kind} block with no body."
    end

    def kind_of(entry)
      (entry['kind'].presence || VisitBlock::TEXT).to_s
    end

    def create_blocks(location, entries)
      VisitBlock.transaction do
        entries.each do |entry|
          location.visit_blocks.create!(title: entry['title'].to_s.strip, kind: kind_of(entry),
                                        body: entry['body'].presence, venues: venues_for(location, entry))
          say "  created  #{entry['title']}"
        end
      end
    rescue ActiveRecord::RecordInvalid => e
      raise Error, "could not create '#{e.record.title}': #{e.record.errors.full_messages.to_sentence}."
    end

    # The entry's venues, by name among the location's own; none (all of the
    # location's venues) when it lists none.
    def venues_for(location, entry)
      names = Array(entry['venues']).map { |name| name.to_s.strip }
      return [] if names.empty?

      venues = location.venues.where(name: names).to_a
      missing = names.reject { |name| venues.any? { |venue| venue.name.casecmp?(name) } }
      return venues if missing.empty?

      raise Error, "'#{entry['title']}' names #{missing.join(', ')}, not a venue at #{location.name_in_sentence}."
    end

    def relative(path)
      path.relative_path_from(Rails.root).to_s
    end

    def say(message)
      @out.puts(message)
    end
  end
end
