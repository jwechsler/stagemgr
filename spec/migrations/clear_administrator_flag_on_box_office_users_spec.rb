require 'rails_helper'
require Rails.root.join('db/migrate/20261224120000_clear_administrator_flag_on_box_office_users')

RSpec.describe ClearAdministratorFlagOnBoxOfficeUsers do
  let(:stamped_long_ago) { Time.current.change(usec: 0) - 30.days }

  def migrate!
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  def user_with(administrator:, box_office:)
    user = FactoryBot.create(:user)
    user.update_columns(is_administrator: administrator, is_box_office_user: box_office, updated_at: stamped_long_ago)
    user
  end

  def stored(user)
    User.where(id: user.id).pick(:is_administrator, :is_box_office_user, :updated_at)
  end

  it 'keeps a user with both flags as Box Office' do
    user = user_with(administrator: true, box_office: true)

    migrate!

    expect(stored(user)).to eq([false, true, stamped_long_ago])
    expect(User.find(user.id).permission_level).to eq(User::BOXOFFICE)
    expect(User.find(user.id)).to be_valid
  end

  it 'gives the user the same abilities after as before' do
    user = user_with(administrator: true, box_office: true)
    probes = [[:manage, DefaultTicketClass], [:manage, User], [:manage, TicketClass], [:read, PaymentType],
              [:perform_analysis, Analysis], [:refund, DonationOrder]]
    answers = -> { probes.map { |action, subject| User.find(user.id).ability.can?(action, subject) } }

    expect { migrate! }.not_to(change { answers.call })
  end

  it 'leaves administrators, box office users and theater users alone' do
    users = [user_with(administrator: true, box_office: false), user_with(administrator: false, box_office: true),
             user_with(administrator: false, box_office: false)]

    expect { migrate! }.not_to(change { users.map { |u| stored(u) } })
  end

  it 'logs the ids it changed' do
    changed = [user_with(administrator: true, box_office: true), user_with(administrator: true, box_office: true)]
    user_with(administrator: true, box_office: false)
    allow(Rails.logger).to receive(:info)

    migrate!

    expect(Rails.logger).to have_received(:info)
      .with("[#{described_class.name}] Cleared is_administrator on 2 Box Office user(s): ids #{changed.map(&:id).inspect}")
  end

  it 'logs that nothing changed when no user has both flags' do
    user_with(administrator: true, box_office: false)
    allow(Rails.logger).to receive(:info)

    expect { migrate! }.not_to raise_error

    expect(Rails.logger).to have_received(:info).with(a_string_including('on 0 Box Office user(s): ids []'))
  end

  it 'can be run twice' do
    user = user_with(administrator: true, box_office: true)

    2.times { migrate! }

    expect(stored(user)).to eq([false, true, stamped_long_ago])
  end

  it 'leaves every user with one role, and a second run changes nothing' do
    both, admin, box_office, producer = [[true, true], [true, false], [false, true], [false, false]]
                                        .map { |a, b| user_with(administrator: a, box_office: b) }
    everyone = -> { User.order(:id).pluck(:id, :is_administrator, :is_box_office_user, :updated_at) }
    # Creating a user can save the ones created before it again, when an
    # earlier example has left a session controller active.
    User.update_all(updated_at: stamped_long_ago)

    migrate!

    expect(everyone.call).to eq([[both.id, false, true, stamped_long_ago], [admin.id, true, false, stamped_long_ago],
                                 [box_office.id, false, true, stamped_long_ago],
                                 [producer.id, false, false, stamped_long_ago]])
    expect(User.where(is_administrator: true, is_box_office_user: true)).to be_empty
    expect(User.order(:id).map(&:permission_level))
      .to eq([User::BOXOFFICE, User::ADMIN, User::BOXOFFICE, User::THEATERUSER])
    expect { migrate! }.not_to(change { everyone.call })
  end

  it 'changes nothing on the way down' do
    user = user_with(administrator: false, box_office: true)

    expect { ActiveRecord::Migration.suppress_messages { described_class.new.down } }.not_to(change { stored(user) })
  end
end
