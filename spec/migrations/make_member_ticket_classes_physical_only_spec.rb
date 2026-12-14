require 'rails_helper'
require Rails.root.join('db/migrate/20261214120000_make_member_ticket_classes_physical_only')

RSpec.describe MakeMemberTicketClassesPhysicalOnly do
  let(:stamped_long_ago) { Time.current.change(usec: 0) - 30.days }

  def migrate!
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  # A class as it stood before the migration: the given admission, and an
  # updated_at the migration must keep.
  def existing(factory, class_code, admission: 'in_person')
    record = FactoryBot.create(factory, class_code: class_code)
    record.update_columns(admission: admission, updated_at: stamped_long_ago)
    record
  end

  def stored(record)
    record.class.where(id: record.id).pick(:admission, :updated_at)
  end

  described_class::MEMBER_CLASS_CODES.each do |code|
    it "makes the #{code} ticket class Physical Only" do
      ticket_class = existing(:ticket_class, code)

      migrate!

      expect(stored(ticket_class)).to eq(['physical_only', stamped_long_ago])
    end

    it "makes the #{code} default ticket class Physical Only" do
      default_class = existing(:default_ticket_class, code)

      migrate!

      expect(stored(default_class)).to eq(['physical_only', stamped_long_ago])
    end
  end

  it 'covers the member and friend codes and no others' do
    expect(described_class::MEMBER_CLASS_CODES).to contain_exactly(
      'MEMBER', 'MEMBER20', 'MEMBER2019', 'STUMEMBER',
      'MEMBERFRIEND', 'MEMBERFRIEND20', 'STUMEMBERFRIEND'
    )
  end

  it 'leaves the comp class that membership offers use alone' do
    comp = existing(:ticket_class, 'WITCOMP')
    default_comp = existing(:default_ticket_class, 'WITCOMP')

    expect { migrate! }.not_to(change { [stored(comp), stored(default_comp)] })
  end

  it 'leaves a class whose code only resembles a member code alone' do
    lookalike = existing(:ticket_class, 'AFTMEMBER')

    expect { migrate! }.not_to(change { stored(lookalike) })
  end

  it 'leaves a member class already set to virtual alone' do
    stream = existing(:ticket_class, 'MEMBER', admission: 'virtual')

    expect { migrate! }.not_to(change { stored(stream) })
  end

  it 'changes nothing when run a second time' do
    ticket_class = existing(:ticket_class, 'MEMBER')
    migrate!

    expect { migrate! }.not_to(change { stored(ticket_class) })
  end
end
