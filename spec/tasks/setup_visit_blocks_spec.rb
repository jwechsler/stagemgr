require 'rails_helper'
require 'tmpdir'
require Rails.root.join('lib/tasks/setup/visit_blocks')

# The seed files under sites/ are real, so the error cases run against a
# throwaway theme directory instead: SiteTheme.root is pointed at it for the
# 'tmptheme' slug only. It lives under tmp/ so the file names in the messages
# stay relative to Rails.root, as they are for a real theme.
RSpec.describe Setup::VisitBlocks do
  let(:out) { StringIO.new }
  let(:theme_slug) { 'tmptheme' }

  around do |example|
    FileUtils.mkdir_p(Rails.root.join('tmp'))
    Dir.mktmpdir('visit-blocks-spec', Rails.root.join('tmp')) do |dir|
      @theme_dir = Pathname(dir)
      example.run
    end
  end

  attr_reader :theme_dir

  before do
    allow(SiteTheme).to receive(:root).and_call_original
    allow(SiteTheme).to receive(:root).with(theme_slug).and_return(theme_dir)
  end

  def write_blocks(contents)
    File.write(theme_dir.join('visit_blocks.yml'), contents)
  end

  def run_with(slug: theme_slug)
    described_class.new(slug: slug, out: out).run
  end

  def relative_file
    theme_dir.join('visit_blocks.yml').relative_path_from(Rails.root).to_s
  end

  let(:valid_yaml) do
    <<~YAML
      - title: Getting Here
        body: Take the train.
      - title: Seating and Admission
        kind: seating_policy
      - title: Bar
        kind: text
        body: We pour **drinks**.
    YAML
  end

  context 'with a home location' do
    let!(:home) { FactoryBot.create(:location, home: true, name: 'Main Building') }

    it 'creates the blocks in file order with their kinds and returns :created' do
      write_blocks(valid_yaml)

      expect(run_with).to eq(:created)

      blocks = home.visit_blocks.reload
      expect(blocks.map(&:title)).to eq(['Getting Here', 'Seating and Admission', 'Bar'])
      expect(blocks.map(&:kind)).to eq([VisitBlock::TEXT, VisitBlock::SEATING_POLICY, VisitBlock::TEXT])
      expect(blocks.first.body).to include('Take the train.')
      expect(blocks.second.body).to be_nil
    end

    it 'names the number of blocks it created in its output' do
      write_blocks(valid_yaml)

      run_with

      expect(out.string).to include('created 3 visit blocks for Main Building')
      expect(out.string).to include(relative_file)
    end

    it 'skips and changes nothing when the home location already has a block' do
      existing = FactoryBot.create(:visit_block, location: home, title: 'Hand-written')
      write_blocks(valid_yaml)

      expect { expect(run_with).to eq(:skipped) }.not_to change(VisitBlock, :count)
      expect(home.visit_blocks.reload).to eq([existing])
      expect(out.string).to include('already has visit blocks')
    end

    it 'creates nothing when a later entry is invalid' do
      write_blocks(<<~YAML)
        - title: Getting Here
          body: Take the train.
        - title: Bar
          body: We pour drinks.
        - title: Broken
          kind: text
      YAML

      expect { run_with }.to raise_error(described_class::Error, /entry 3 \(Broken\).*no body/)
      expect(VisitBlock.count).to eq(0)
    end

    describe 'operator-facing errors' do
      it 'reports when no site theme is configured' do
        allow(SiteTheme).to receive(:slug).and_return(nil)

        expect { run_with(slug: :configured) }
          .to raise_error(described_class::Error, /no site theme is configured.*site_theme:/)
        expect { run_with(slug: nil) }.to raise_error(described_class::Error, /no site theme is configured/)
      end

      it 'reports an invalid slug' do
        expect { run_with(slug: '../etc') }.to raise_error(described_class::Error, %r{Invalid site_theme "\.\./etc"})
      end

      it 'reports a theme with no visit_blocks.yml' do
        expect { run_with }
          .to raise_error(described_class::Error, "the tmptheme theme has no #{relative_file}.")
      end

      it 'reports YAML that does not parse' do
        write_blocks("- title: [unclosed\n")

        expect { run_with }.to raise_error(described_class::Error, /#{Regexp.escape(relative_file)} is not valid YAML/)
      end

      it 'reports a file that is not a list' do
        write_blocks("title: Getting Here\nbody: Take the train.\n")

        expect { run_with }.to raise_error(described_class::Error, /must be a YAML list of visit blocks/)
      end

      it 'reports an entry that is not a mapping' do
        write_blocks("- Getting Here\n")

        expect { run_with }.to raise_error(described_class::Error, /entry 1 in .* must be a mapping with a title/)
      end

      it 'reports an entry with no title' do
        write_blocks("- body: Take the train.\n")

        expect { run_with }.to raise_error(described_class::Error, /entry 1 in .* has no title/)
      end

      it 'reports an unknown kind' do
        write_blocks("- title: Parking\n  kind: parking\n  body: Lot.\n")

        expect { run_with }.to raise_error(
          described_class::Error, /entry 1 \(Parking\) .* has unknown kind "parking"; use one of text, seating_policy/
        )
      end

      it 'reports a text entry with no body' do
        write_blocks("- title: Getting Here\n")

        expect { run_with }.to raise_error(described_class::Error, /entry 1 \(Getting Here\) .* text block with no body/)
      end

      it 'reports a digital ticket entry with no body' do
        write_blocks("- title: Getting Here\n  body: Take the train.\n- title: Door Ticket\n  kind: digital_ticket\n")

        expect { run_with }.to raise_error(
          described_class::Error, /entry 2 \(Door Ticket\) .* digital_ticket block with no body/
        )
        expect(VisitBlock.count).to eq(0)
      end

      it 'reports a non-digital ticket entry with no body' do
        write_blocks("- title: Getting Here\n  body: Take the train.\n- title: Pickup\n  kind: non_digital_ticket\n")

        expect { run_with }.to raise_error(
          described_class::Error, /entry 2 \(Pickup\) .* non_digital_ticket block with no body/
        )
        expect(VisitBlock.count).to eq(0)
      end

      it 'reports venues that are not a list' do
        write_blocks("- title: Bar\n  body: Drinks.\n  venues: Main Stage\n")

        expect { run_with }.to raise_error(described_class::Error, /entry 1 \(Bar\) .* must list its venues as a YAML list/)
        expect(VisitBlock.count).to eq(0)
      end
    end

    describe 'digital ticket entries and venues' do
      let!(:main_stage) { FactoryBot.create(:venue, name: 'Main Stage', location: home) }
      let!(:studio) { FactoryBot.create(:venue, name: 'Studio', location: home) }

      it 'loads a digital ticket entry with a body' do
        write_blocks("- title: Door Ticket\n  kind: digital_ticket\n  body: Show this code.\n")

        expect(run_with).to eq(:created)

        block = home.visit_blocks.reload.sole
        expect(block).to be_digital_ticket
        expect(block.body).to include('Show this code.')
        expect(block.venues).to be_empty
      end

      it 'loads a non-digital ticket entry with a body beside a digital one' do
        write_blocks(<<~YAML)
          - title: Door Ticket
            kind: digital_ticket
            body: Show this code.
          - title: Pickup
            kind: non_digital_ticket
            body: Collect your tickets at the box office.
        YAML

        expect(run_with).to eq(:created)

        pickup = home.visit_blocks.reload.find_by!(title: 'Pickup')
        expect(pickup).to be_non_digital_ticket
        expect(pickup.body).to include('Collect your tickets at the box office.')
        expect(pickup.venues).to be_empty
      end

      it 'limits a block to the venues named, matching names case-insensitively' do
        write_blocks(<<~YAML)
          - title: Door Ticket
            kind: digital_ticket
            body: Show this code.
            venues:
              - main stage
          - title: Studio bar
            body: Drinks.
            venues: [STUDIO, Main Stage]
        YAML

        run_with

        blocks = home.visit_blocks.reload
        expect(blocks.first.venues).to eq([main_stage])
        expect(blocks.second.venues).to contain_exactly(main_stage, studio)
      end

      it 'aborts on a venue name not at the home location and creates nothing' do
        write_blocks(<<~YAML)
          - title: Getting Here
            body: Take the train.
          - title: Door Ticket
            kind: digital_ticket
            body: Show this code.
            venues: [Main Stage, Rooftop]
        YAML

        expect { run_with }.to raise_error(described_class::Error, /'Door Ticket' names Rooftop, not a venue at Main Building/)
        expect(VisitBlock.count).to eq(0)
      end

      it 'fails two overlapping digital entries with the overlap message and creates nothing' do
        write_blocks(<<~YAML)
          - title: Door Ticket
            kind: digital_ticket
            body: Show this code.
          - title: Stage Ticket
            kind: digital_ticket
            body: Show this code at the stage.
            venues: [Main Stage]
        YAML

        expect { run_with }.to raise_error(
          described_class::Error, /could not create 'Stage Ticket': .*overlap another digital ticket block/
        )
        expect(VisitBlock.count).to eq(0)
      end
    end
  end

  it 'reports when there is no home location, creating nothing' do
    FactoryBot.create(:location, home: false)
    write_blocks(valid_yaml)

    expect { run_with }.to raise_error(described_class::Error, /there is no home location yet/)
    expect(VisitBlock.count).to eq(0)
  end

  describe 'the shipped seed files' do
    let!(:home) { FactoryBot.create(:location, home: true) }
    let(:helpers) { ApplicationController.helpers }

    def expect_bodies_to_render(blocks)
      blocks.select(&:text?).each do |block|
        expect { helpers.display_markdown(block.body) }.not_to raise_error
        expect(helpers.display_markdown(block.body)).to be_present
      end
    end

    it "loads the theaterwit theme's four blocks in order" do
      expect(run_with(slug: 'theaterwit')).to eq(:created)

      blocks = home.visit_blocks.reload
      expect(blocks.map(&:title))
        .to eq(['Getting Here', 'Pre-show Dining Recommendations', 'Seating and Admission', 'Bar'])
      expect(blocks.third.kind).to eq(VisitBlock::SEATING_POLICY)
      expect(blocks.map(&:kind).count(VisitBlock::SEATING_POLICY)).to eq(1)
      expect_bodies_to_render(blocks)
      expect(helpers.display_markdown(blocks.second.body)).to include('href="http://www.kubochicago.com"')
    end

    it "loads the example theme's two blocks" do
      expect(run_with(slug: 'example')).to eq(:created)

      blocks = home.visit_blocks.reload
      expect(blocks.map(&:title)).to eq(['Getting Here', 'Seating and Admission'])
      expect(blocks.map(&:kind)).to eq([VisitBlock::TEXT, VisitBlock::SEATING_POLICY])
      expect_bodies_to_render(blocks)
    end
  end
end
