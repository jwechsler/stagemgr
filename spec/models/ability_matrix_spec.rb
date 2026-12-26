require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# Who may do what, asked of Ability directly: one example per row and persona.
# Rows are in spec/support/authorization_matrix/ability_rows; the cast is
# AuthorizationMatrix::World. Checks are made on record instances, because a
# check on a class passes whenever any rule exists for it.
RSpec.describe 'Ability matrix', :authz do
  matrix = AuthorizationMatrix.load_ability_rows
  rows = matrix.ability_rows.values
  reach_rows = matrix.reach_rows.values

  def subject_for(world, subject)
    subject.is_a?(Symbol) && world.key?(subject) ? world[subject] : subject
  end

  # accessible_by ids as a set: Performance's default scope joins its
  # allocations, which repeats rows.
  def reached_ids(world, model, persona)
    model.accessible_by(world.ability(persona)).pluck(:id).uniq.sort
  end

  def expected_ids(world, model, expected)
    case expected
    when :all then model.pluck(:id).uniq.sort
    when :none then []
    else world.ids(expected).sort
    end
  end

  shared_examples 'the ability matrix' do |default_first:|
    # The world is built once for the group: it is read-only here, and
    # building it for each of several hundred examples would take minutes.
    before(:all) { @world = AuthorizationMatrix::World.build(default_first: default_first) }
    after(:all) { DatabaseCleaner.clean_with(:deletion) }

    let(:world) { @world }

    it 'has one default theater, the house' do
      expect(Theater.default_theater).to eq(world.default_theater)
      expect(world.default_theater.id == Theater.minimum(:id)).to eq(default_first)
    end

    rows.group_by(&:section).each do |section, section_rows|
      describe section do
        section_rows.each do |row|
          row.cells.each do |persona, allowed|
            it "#{persona} #{allowed ? 'can' : 'cannot'} #{row.label}" do
              ability = world.ability(persona)

              expect(ability.can?(row.action, subject_for(world, row.subject))).to eq(allowed)
            end
          end
        end
      end
    end

    describe 'records reached through accessible_by' do
      reach_rows.each do |row|
        row.cells.each do |persona, expected|
          it "#{persona} reaches #{expected.inspect} of #{row.model}" do
            expect(reached_ids(world, row.model, persona)).to eq(expected_ids(world, row.model, expected))
          end
        end
      end
    end
  end

  context 'when the default theater was created first' do
    it_behaves_like 'the ability matrix', default_first: true
  end

  context 'when the default theater does not have the lowest id' do
    it_behaves_like 'the ability matrix', default_first: false
  end

  describe 'the rows themselves' do
    it 'ask about every persona on every row' do
      incomplete = (rows + reach_rows).reject do |row|
        (AuthorizationMatrix::ABILITY_PERSONAS - row.cells.keys).empty?
      end

      expect(incomplete.map { |row| row.try(:label) || row.model.name }).to be_empty
    end
  end
end
