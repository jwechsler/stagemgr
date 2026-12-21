require 'csv'

# Matches CSV import headers ignoring case and surrounding whitespace.
#
# A header is cleaned first: anything outside ASCII (a byte order mark on the
# first header) is removed and surrounding whitespace trimmed. A cleaned header
# that matches one of the import's known headers ignoring case comes back in
# the known spelling; any other header comes back cleaned. nil stays nil.
#
#   CSV.foreach(path, headers: true, header_converters: ImportHeaders.converter(HEADERS))
#   ImportHeaders.canonical(' seating ', %w[Seating]) # => "Seating"
#
# An import refuses a file missing a required header before it imports or
# changes anything, and records "Error: #{missing_message(...)}" in its notes.
module ImportHeaders
  ASCII_ONLY = { invalid: :replace, undef: :replace, replace: '' }.freeze

  def self.canonical(header, known_headers)
    return if header.nil?

    cleaned = header.to_s.encode(Encoding::US_ASCII, **ASCII_ONLY).strip
    known_headers.find { |known| known.casecmp?(cleaned) } || cleaned
  end

  # Maps each header of a file's first row to its 1-based column position, for
  # the imports that read cells by index. When two columns clean to the same
  # header the first one wins, as CSV::Row#[] does for the header_converters
  # imports, so every import follows the same rule.
  def self.positions(header_row, known_headers)
    header_row.each_with_index.with_object({}) do |(header, index), positions|
      positions[canonical(header, known_headers)] ||= index + 1
    end
  end

  # A lambda for CSV's header_converters: option.
  def self.converter(known_headers)
    ->(header) { canonical(header, known_headers) }
  end

  # The canonical headers of a file's first row; empty for an empty file.
  def self.from_file(path, known_headers)
    header_row = CSV.open(path, &:shift) || []
    header_row.map { |header| canonical(header, known_headers) }
  end

  # The required headers absent from an already-canonicalised header list,
  # in the order they are required.
  def self.missing(headers, required)
    required - headers.compact
  end

  # The one message every import gives for a file missing required headers;
  # it names every missing header.
  def self.missing_message(missing)
    "Missing required #{'column'.pluralize(missing.size)}: #{missing.join(', ')}"
  end
end
