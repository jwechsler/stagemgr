require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/sample_email')

RSpec.describe SampleEmails::VisitBlockEmail, type: :service do
  include_context 'a sample email service'

  let!(:default_theater) { FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let!(:location) { FactoryBot.create(:location, name: 'Annex Hall') }
  let!(:zeta_room) { FactoryBot.create(:venue, name: 'Zeta Room', location: location) }
  let!(:alpha_room) { FactoryBot.create(:venue, name: 'Alpha Room', location: location) }
  let!(:beta_room) { FactoryBot.create(:venue, name: 'Beta Room', location: location) }

  let(:draft) { { title: 'Draft Parking', kind: VisitBlock::TEXT, body: 'Park in the **draft lot**.', venue_scope: 'all' } }
  let(:sample) { sample_for(draft) }

  def sample_for(visit_block, visit_block_id: nil)
    described_class.new(user: user, params: params_for(
      { location_id: location.id, visit_block_id: visit_block_id, visit_block: visit_block }.compact
    ))
  end

  def join_row_count
    ActiveRecord::Base.connection.select_value('SELECT COUNT(*) FROM visit_blocks_venues').to_i
  end

  it_behaves_like 'a sample email'

  describe '.authorized?' do
    let(:box_office) { FactoryBot.create(:user, is_box_office_user: true) }
    let(:theater_user) { FactoryBot.create(:user, theaters: [default_theater]) }

    it 'lets a box office user or administrator send a sample for a known location' do
      expect(described_class.authorized?(box_office.ability, { location_id: location.id })).to be(true)
      expect(described_class.authorized?(user.ability, { location_id: location.id })).to be(true)
    end

    it 'denies a theater user' do
      expect(described_class.authorized?(theater_user.ability, { location_id: location.id })).to be(false)
    end

    it 'denies a missing or unknown location' do
      expect(described_class.authorized?(box_office.ability, {})).to be(false)
      expect(described_class.authorized?(box_office.ability, { location_id: 0 })).to be(false)
    end
  end

  it "shows a new block's draft title and rendered body" do
    sample.deliver!

    expect(last_mail_body).to include('Draft Parking')
    expect(last_mail_body).to include('Park in the <strong>draft lot</strong>.')
  end

  describe 'a digital ticket draft' do
    let(:digital_draft) do
      { title: 'Draft Door Ticket', kind: VisitBlock::DIGITAL_TICKET, body: 'Show **this code** at the door.',
        venue_scope: 'all' }
    end

    it 'sends one mail with the draft title and text and the QR code inline' do
      expect { sample_for(digital_draft).deliver! }.to change { ActionMailer::Base.deliveries.count }.by(1)

      mail = ActionMailer::Base.deliveries.last
      expect(last_mail_body).to include('Draft Door Ticket', 'Show <strong>this code</strong> at the door.')
      expect(mail.attachments.select(&:inline?).map(&:filename)).to eq([DigitalTicket::QR_ATTACHMENT])
      expect(DigitalTicket::QR_ATTACHMENT).to eq('digital-ticket.jpg')
    end

    it 'leaves no block or order behind' do
      expect { sample_for(digital_draft).deliver! }
        .not_to(change { [VisitBlock.count, join_row_count, Order.count, Production.count] })
    end

    it 'sends a text block sample with no attachment' do
      sample.deliver!

      expect(ActionMailer::Base.deliveries.last.attachments).to be_empty
    end
  end

  context 'with a saved block' do
    let!(:saved_block) do
      FactoryBot.create(:visit_block, location: location, title: 'Saved Parking', body: 'Saved **lot** text.',
                                      venue_ids: [alpha_room.id], venue_scope: VisitBlock::SOME_VENUES)
    end
    let!(:other_block) { FactoryBot.create(:visit_block, location: location, title: 'Other Block') }

    def saved_state
      saved_block.reload
      [saved_block.title, saved_block.body, saved_block.venue_ids.sort, saved_block.position]
    end

    it "shows the edited block's draft, not its saved text" do
      sample_for(draft, visit_block_id: saved_block.id).deliver!

      expect(last_mail_body).to include('Draft Parking', 'Park in the <strong>draft lot</strong>.')
      expect(last_mail_body).not_to include('Saved Parking')
      expect(last_mail_body).not_to include('Saved <strong>lot</strong> text.')
    end

    it 'leaves the saved block, its venues, its position and the other records as they were' do
      before_state = saved_state
      counts = -> { [VisitBlock.count, join_row_count, Order.count, Production.count] }

      limited_draft = draft.merge(venue_scope: VisitBlock::SOME_VENUES, venue_ids: [beta_room.id.to_s])

      expect { sample_for(limited_draft, visit_block_id: saved_block.id).deliver! }.not_to(change { counts.call })

      expect(saved_state).to eq(before_state)
    end

    it 'restores the venue selection when the draft switches the block from some venues to all' do
      before_state = saved_state
      before_joins = join_row_count

      sample_for(draft.merge(venue_scope: VisitBlock::ALL_VENUES), visit_block_id: saved_block.id).deliver!

      expect(saved_state).to eq(before_state)
      expect(saved_block.reload.venue_ids).to eq([alpha_room.id])
      expect(join_row_count).to eq(before_joins)
    end

    it 'leaves no block behind after previewing a new one' do
      expect { sample.deliver! }.not_to(change { [VisitBlock.count, join_row_count] })
      expect(other_block.reload.position).to be > saved_block.reload.position
    end

    it 'refuses a block from another location' do
      stranger = FactoryBot.create(:visit_block, location: FactoryBot.create(:location, name: 'Elsewhere'))

      expect { sample_for(draft, visit_block_id: stranger.id).deliver! }
        .to raise_error(ActiveRecord::RecordNotFound)
      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end

  it 'previews the first by name of the venues a limited draft applies to' do
    allow(SampleOrderBuilder).to receive(:build_sample_order).and_call_original

    sample_for(draft.merge(venue_scope: VisitBlock::SOME_VENUES,
                           venue_ids: ['', zeta_room.id.to_s, beta_room.id.to_s])).deliver!

    expect(SampleOrderBuilder).to have_received(:build_sample_order)
      .with(default_theater, user.email, hash_including(venue_id: beta_room.id), digital_ticket: false)
    expect(last_mail_body).to include('Draft Parking')
  end

  it "previews the location's first venue by name when the draft applies to all of them" do
    allow(SampleOrderBuilder).to receive(:build_sample_order).and_call_original

    sample.deliver!

    expect(SampleOrderBuilder).to have_received(:build_sample_order)
      .with(default_theater, user.email, hash_including(venue_id: alpha_room.id), digital_ticket: false)
  end

  it 'ignores draft venues from another location' do
    foreign_venue = FactoryBot.create(:venue, name: 'Aardvark Room', location: FactoryBot.create(:location))
    allow(SampleOrderBuilder).to receive(:build_sample_order).and_call_original

    sample_for(draft.merge(venue_scope: VisitBlock::SOME_VENUES,
                           venue_ids: [foreign_venue.id.to_s, zeta_room.id.to_s])).deliver!

    expect(SampleOrderBuilder).to have_received(:build_sample_order)
      .with(default_theater, user.email, hash_including(venue_id: zeta_room.id), digital_ticket: false)
  end

  it 'raises a friendly error when the location has no venues' do
    empty = FactoryBot.create(:location, name: 'Empty Lot')
    service = described_class.new(user: user, params: params_for(location_id: empty.id, visit_block: draft))

    expect { service.deliver! }.to raise_error(SampleEmails::Error, /Add a venue to this location/)
    expect(VisitBlock.where(location: empty)).to be_empty
    expect(ActionMailer::Base.deliveries).to be_empty
  end
end
