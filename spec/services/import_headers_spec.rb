require 'rails_helper'

RSpec.describe ImportHeaders do
  let(:known) { %w[PerformanceCode Seating NumberOfTickets] }

  describe '.canonical' do
    it 'keeps a nil header nil' do
      expect(described_class.canonical(nil, known)).to be_nil
    end

    it 'returns the known spelling for a header in a different case' do
      expect(described_class.canonical('seating', known)).to eq('Seating')
      expect(described_class.canonical('PERFORMANCECODE', known)).to eq('PerformanceCode')
    end

    it 'ignores whitespace around the header' do
      expect(described_class.canonical("  numberoftickets\t", known)).to eq('NumberOfTickets')
    end

    it 'drops a byte order mark on the first header' do
      expect(described_class.canonical("\uFEFFPerformanceCode", known)).to eq('PerformanceCode')
    end

    it 'returns an unknown header cleaned but otherwise unchanged' do
      expect(described_class.canonical(" \uFEFFSome Other Column ", known)).to eq('Some Other Column')
    end
  end

  describe '.positions' do
    it 'maps each canonical header to its 1-based column position' do
      expect(described_class.positions(["\uFEFFperformancecode", ' SEATING ', 'Notes'], known))
        .to eq('PerformanceCode' => 1, 'Seating' => 2, 'Notes' => 3)
    end

    it 'keeps the first of two headers that differ only by case or padding' do
      expect(described_class.positions(['Seating', 'PerformanceCode', ' seating '], known))
        .to eq('Seating' => 1, 'PerformanceCode' => 2)
    end
  end

  describe '.converter' do
    it 'works as a CSV header converter' do
      csv = "\uFEFF performancecode ,SEATING,Notes\nPRD0101,\"A1,A2\",hello\n"

      rows = CSV.parse(csv, headers: true, header_converters: described_class.converter(known))

      expect(rows.headers).to eq(%w[PerformanceCode Seating Notes])
      expect(rows.first.to_h).to eq('PerformanceCode' => 'PRD0101', 'Seating' => 'A1,A2', 'Notes' => 'hello')
    end
  end

  describe '.missing' do
    let(:required) { %w[PerformanceCode TicketClass Seating] }

    it 'lists the absent required headers in the order they are required' do
      expect(described_class.missing(%w[Notes TicketClass], required)).to eq(%w[PerformanceCode Seating])
    end

    it 'ignores nil headers from blank header cells' do
      expect(described_class.missing([nil, 'Seating', nil], required)).to eq(%w[PerformanceCode TicketClass])
    end

    it 'is empty when every required header is present' do
      expect(described_class.missing(%w[Seating Notes TicketClass PerformanceCode], required)).to eq([])
    end
  end

  describe '.missing_message' do
    it 'uses the singular for one missing column' do
      expect(described_class.missing_message(%w[TicketClass])).to eq('Missing required column: TicketClass')
    end

    it 'uses the plural and names every missing column' do
      expect(described_class.missing_message(%w[PerformanceCode TicketClass Seating]))
        .to eq('Missing required columns: PerformanceCode, TicketClass, Seating')
    end
  end

  describe '.from_file' do
    def file_with(content)
      file = Tempfile.new(['headers', '.csv'])
      file.write(content)
      file.close
      tempfiles << file
      file.path
    end

    def tempfiles
      @tempfiles ||= []
    end

    after { tempfiles.each(&:unlink) }

    it 'returns the canonical headers of the first row' do
      path = file_with("\uFEFF performancecode ,SEATING,,Notes\nPRD0101,A1,,hello\n")

      expect(described_class.from_file(path, known)).to eq(['PerformanceCode', 'Seating', nil, 'Notes'])
    end

    it 'returns an empty list for an empty file' do
      expect(described_class.from_file(file_with(''), known)).to eq([])
    end
  end
end
