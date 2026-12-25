require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# What a theater user may reach, asked of Ability directly. The cast is
# AuthorizationMatrix::World (theater A's user is producer_own, theater B's
# is producer_other) plus the records added below. The world is built once
# and only read; an example that needs another record creates it inside its
# own transaction.
RSpec.describe Ability, 'for a theater user' do
  before(:all) do
    @world = AuthorizationMatrix::World.build
    @cast = build_cast(@world)
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:cast) { @cast }

  def patron(last_name)
    FactoryBot.create(:address, first_name: 'Reach', last_name: last_name, full_name: "Reach #{last_name}")
  end

  def tag(address, theater)
    AddressTag.create!(address: address, theater: theater, tag_label: 'Reach List', tag_value: 'yes')
  end

  def donation(address, theater)
    FactoryBot.create(:donation_order, theater: theater, status: Order::PROCESSED, address: address)
  end

  def theater_user(*theaters)
    FactoryBot.create(:user, :producer, theaters: theaters)
  end

  # Patrons named for how they are tied to a theater, an inactive theater
  # with a user of its own, and a user with no theaters.
  def build_cast(world)
    cast = {}
    cast[:dormant_theater] = FactoryBot.create(:theater, name: 'Reach Dormant Company',
                                                         theater_class: Theater::VISITING, status: Theater::INACTIVE)
    cast[:tag_b_only] = patron('TagB').tap { |address| tag(address, world.theater_b) }
    cast[:order_and_tag_a] = patron('Both').tap do |address|
      donation(address, world.theater_a)
      tag(address, world.theater_a)
    end
    cast[:order_a_tag_b] = patron('Shared').tap do |address|
      donation(address, world.theater_a)
      tag(address, world.theater_b)
    end
    cast[:dormant_order] = patron('DormantOrder').tap { |address| donation(address, cast[:dormant_theater]) }
    cast[:dormant_tag] = patron('DormantTag').tap { |address| tag(address, cast[:dormant_theater]) }
    cast[:producer_dormant] = theater_user(cast[:dormant_theater])
    cast[:producer_none] = theater_user
    cast
  end

  def user_for(persona)
    cast.key?(persona) ? cast[persona] : world.user(persona)
  end

  def ability_for(persona)
    described_class.new(user_for(persona))
  end

  def record(key)
    cast.key?(key) ? cast[key] : world[key]
  end

  def ids(keys)
    keys.map { |key| record(key).id }.sort
  end

  # The ids accessible_by returns, as a set: Performance's default scope
  # joins its allocations, which repeats rows.
  def scoped_ids(model, ability, action)
    model.accessible_by(ability, action).pluck(:id).uniq.sort
  end

  # The ids of the records the same ability allows one at a time.
  def allowed_ids(model, ability, action)
    model.all.uniq.select { |one| ability.can?(action, one) }.map(&:id).sort
  end

  personas = [*AuthorizationMatrix::ABILITY_PERSONAS, :producer_dormant, :producer_none]

  describe 'patrons' do
    reach = {
      producer_own: %i[patron_order_a patron_donor_a patron_tag_a order_and_tag_a order_a_tag_b],
      producer_other: %i[patron_order_b patron_donor_b tag_b_only order_a_tag_b],
      producer_default: %i[patron_order_default patron_donor_default patron_lgl],
      producer_resident_own: %i[patron_order_a patron_donor_a patron_tag_a order_and_tag_a order_a_tag_b],
      producer_multi: %i[patron_order_a patron_donor_a patron_tag_a order_and_tag_a order_a_tag_b],
      producer_copro: [],
      producer_dormant: %i[dormant_order dormant_tag],
      producer_none: []
    }

    reach.each do |persona, keys|
      %i[read update].each do |action|
        it "#{persona} may #{action} exactly the patrons of their theaters, as a list and one at a time" do
          ability = ability_for(persona)

          expect(scoped_ids(Address, ability, action)).to eq(ids(keys))
          expect(allowed_ids(Address, ability, action)).to eq(ids(keys))
        end
      end
    end

    it 'reaches a patron through a tag alone' do
      expect(ability_for(:producer_own).can?(:read, world.patron_tag_a)).to be true
      expect(ability_for(:producer_other).can?(:read, cast[:tag_b_only])).to be true
      expect(ability_for(:producer_own).can?(:read, cast[:tag_b_only])).to be false
    end

    it 'reaches a patron through an order alone' do
      expect(ability_for(:producer_own).can?(:read, world.patron_order_a)).to be true
      expect(ability_for(:producer_own).can?(:read, world.patron_donor_a)).to be true
      expect(ability_for(:producer_other).can?(:read, world.patron_order_a)).to be false
    end

    it 'lets each theater reach a patron who has an order at one and a tag of the other' do
      shared = cast[:order_a_tag_b]

      expect(ability_for(:producer_own).can?(:update, shared)).to be true
      expect(ability_for(:producer_other).can?(:update, shared)).to be true
      expect(ability_for(:producer_default).can?(:update, shared)).to be false
    end

    it 'reaches nobody with neither an order nor a tag of their theaters' do
      %i[patron_unrelated patron_pass_holder].each do |key|
        (personas - AuthorizationMatrix::STAFF).each do |persona|
          expect(ability_for(persona).can?(:read, world[key])).to be(false), "#{persona} reads #{key}"
        end
      end
    end

    it 'counts an inactive theater as one of the user\'s theaters' do
      ability = ability_for(:producer_dormant)

      expect(ability.can?(:update, cast[:dormant_order])).to be true
      expect(ability.can?(:update, cast[:dormant_tag])).to be true
      expect(ability.can?(:read, world.patron_order_a)).to be false
    end

    it 'gives a user with no theaters no patrons' do
      ability = ability_for(:producer_none)

      expect(Address.accessible_by(ability)).to be_empty
      expect(Address.all.select { |address| ability.can?(:read, address) }).to be_empty
    end

    it 'does not reach a patron who is only the gift recipient of an order at the theater' do
      other = patron('Recipient')
      TicketOrder.where(id: world.ticket_order_a.id).update_all(recipient_address_id: other.id)

      expect(ability_for(:producer_own).can?(:read, other)).to be false
      expect(Address.accessible_by(ability_for(:producer_own)).where(id: other.id)).to be_empty
    end

    it 'gives staff every patron' do
      AuthorizationMatrix::STAFF.each do |persona|
        ability = ability_for(persona)

        expect(scoped_ids(Address, ability, :update)).to eq(Address.pluck(:id).sort)
        expect(allowed_ids(Address, ability, :update)).to eq(Address.pluck(:id).sort)
      end
    end

    it 'gives a visitor who is not signed in no patrons' do
      ability = ability_for(:anonymous)

      expect(Address.accessible_by(ability)).to be_empty
      expect(allowed_ids(Address, ability, :read)).to be_empty
    end
  end

  describe 'lists and single records agree' do
    models = [Address, TicketOrder, DonationOrder, FlexPassOrder, MembershipOrder, Production, Performance,
              Theater, FlexPassOffer]

    before do
      # Orders of the kinds a theater user is not given, one of them carrying
      # a theater id as older records do.
      pass_order = FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_only_a, address: patron('Pass'))
      pass_order.update_column(:theater_id, world.theater_a.id)
      FactoryBot.create(:membership_order, address: patron('Member'))
    end

    personas.each do |persona|
      models.each do |model|
        %i[read update].each do |action|
          it "#{persona}: #{action} #{model.name}" do
            ability = ability_for(persona)

            expect(scoped_ids(model, ability, action)).to eq(allowed_ids(model, ability, action))
          end
        end
      end
    end
  end

  describe 'orders' do
    let(:pass_order) do
      FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_only_a, address: patron('Pass')).tap do |order|
        order.update_column(:theater_id, world.theater_a.id)
      end
    end
    let(:membership_order) do
      FactoryBot.create(:membership_order, address: patron('Member')).tap do |order|
        order.update_column(:theater_id, world.theater_a.id)
      end
    end
    let(:ability) { ability_for(:producer_own) }

    it 'scopes ticket orders and donation orders by their own class' do
      expect(TicketOrder.accessible_by(ability)).to contain_exactly(world.ticket_order_a)
      expect(DonationOrder.accessible_by(ability).pluck(:id)).to include(world.donation_order_a.id)
      expect(DonationOrder.accessible_by(ability).pluck(:theater_id).uniq).to eq([world.theater_a.id])
    end

    it 'gives no pass or membership order, even one that carries the theater' do
      expect(ability.can?(:read, pass_order)).to be false
      expect(ability.can?(:read, membership_order)).to be false
      expect(FlexPassOrder.accessible_by(ability)).to be_empty
      expect(MembershipOrder.accessible_by(ability)).to be_empty
    end

    it 'does not let a theater user update a donation order' do
      expect(ability.can?(:update, world.donation_order_a)).to be false
      expect(ability.can?(:update_notes, world.donation_order_a)).to be true
      expect(DonationOrder.accessible_by(ability, :update)).to be_empty
    end

    # A rule on a subclass becomes a condition on the type column when the
    # query starts from Order, and only one subclass's rule survives, for
    # every role. Code that lists orders starts from the subclass or uses
    # Order.allowed_for.
    it 'never returns from Order.accessible_by an order the user may not read' do
      pass_order
      membership_order

      [*AuthorizationMatrix::ABILITY_PERSONAS, :producer_dormant, :producer_none].each do |persona|
        ability = ability_for(persona)
        refused = Order.accessible_by(ability).reject { |order| ability.can?(:read, order) }

        expect(refused).to be_empty, "#{persona} is given #{refused.map(&:class).tally}"
      end
    end

    it 'returns from Order.accessible_by only orders of the user\'s theaters' do
      pass_order
      membership_order

      expect(Order.accessible_by(ability).pluck(:theater_id).uniq).to eq([world.theater_a.id])
    end

    it 'does not return every readable order from Order.accessible_by' do
      readable = Order.all.select { |order| ability.can?(:read, order) }

      expect(readable).to include(world.ticket_order_a, world.donation_order_a)
      expect(Order.accessible_by(ability).pluck(:type).uniq).to eq(['DonationOrder'])
    end

    it 'gives a user with no theaters no orders' do
      none = ability_for(:producer_none)

      [Order, TicketOrder, DonationOrder].each { |model| expect(model.accessible_by(none)).to be_empty }
      expect(none.can?(:read, world.ticket_order_a)).to be false
    end
  end

  describe 'donor information' do
    def donor_info?(user)
      described_class.new(user).can?(:view_donor_info, Address)
    end

    it 'is shown to a user of the default theater' do
      expect(donor_info?(world.producer_default)).to be true
    end

    it 'is shown to a user of the default theater and another theater' do
      expect(donor_info?(theater_user(world.theater_a, world.default_theater))).to be true
    end

    it 'is not shown to a user of a co-production theater, who is resident' do
      expect(world.producer_copro.is_resident?).to be true
      expect(donor_info?(world.producer_copro)).to be false
    end

    it 'is not shown to a user of a resident company, who is resident' do
      expect(world.producer_resident_own.is_resident?).to be true
      expect(donor_info?(world.producer_resident_own)).to be false
    end

    it 'is not shown to a user of a visiting company or of no theater' do
      expect(donor_info?(world.producer_own)).to be false
      expect(donor_info?(cast[:producer_none])).to be false
    end

    it 'follows the default theater, not a second theater of the default class' do
      second = FactoryBot.create(:theater, name: 'Reach Second House', theater_class: Theater::DEFAULT)

      expect(Theater.default_theater).to eq(world.default_theater)
      expect(donor_info?(theater_user(second))).to be false
    end

    it 'is shown to staff and not to a visitor who is not signed in' do
      expect(donor_info?(world.box_office)).to be true
      expect(donor_info?(world.administrator)).to be true
      expect(donor_info?(nil)).to be false
    end
  end

  describe 'patron email in exports' do
    it 'is separate from donor information' do
      copro = described_class.new(world.producer_copro)
      house = described_class.new(world.producer_default)

      expect([copro.can?(:view_email, Address), copro.can?(:view_donor_info, Address)]).to eq([true, false])
      expect([house.can?(:view_email, Address), house.can?(:view_donor_info, Address)]).to eq([true, true])
    end

    it 'is not given through an inactive theater' do
      expect(described_class.new(cast[:producer_dormant]).can?(:view_email, Address)).to be false
    end
  end
end
