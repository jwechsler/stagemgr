require 'rails_helper'

# A theater user is resident through an active theater that is a resident
# company, a co-producer or the default theater. Resident users may take
# patron email addresses away in exports (:view_email).
RSpec.describe User, '#is_resident?' do
  def theater(theater_class, status: Theater::ACTIVE)
    FactoryBot.create(:theater, name: "Resident Spec #{theater_class} #{status}", theater_class: theater_class,
                                status: status)
  end

  def producer(*theaters)
    FactoryBot.create(:user, :producer, theaters: theaters)
  end

  [Theater::RESIDENT, Theater::COPRO, Theater::DEFAULT].each do |theater_class|
    it "is true through an active #{theater_class} theater" do
      user = producer(theater(theater_class))

      expect(user.is_resident?).to be true
      expect(user.ability.can?(:view_email, Address)).to be true
    end

    it "is false when the user's only #{theater_class} theater is inactive" do
      user = producer(theater(theater_class, status: Theater::INACTIVE))

      expect(user.is_resident?).to be false
      expect(user.ability.can?(:view_email, Address)).to be false
    end
  end

  [Theater::VISITING, Theater::GUESTARTIST].each do |theater_class|
    it "is false through an active #{theater_class} theater" do
      user = producer(theater(theater_class))

      expect(user.is_resident?).to be false
      expect(user.ability.can?(:view_email, Address)).to be false
    end
  end

  it 'is true when one of several theaters qualifies' do
    user = producer(theater(Theater::VISITING), theater(Theater::RESIDENT, status: Theater::INACTIVE),
                    theater(Theater::COPRO))

    expect(user.is_resident?).to be true
  end

  it 'is false for a theater user with no theaters' do
    expect(producer.is_resident?).to be false
  end

  it 'is false for staff, who are not theater users' do
    resident = theater(Theater::RESIDENT)

    expect(FactoryBot.create(:user, :box_office, theaters: [resident]).is_resident?).to be false
    expect(FactoryBot.create(:admin_user, theaters: [resident]).is_resident?).to be false
  end

  it 'leaves staff able to export patron email' do
    expect(FactoryBot.create(:user, :box_office).ability.can?(:view_email, Address)).to be true
    expect(FactoryBot.create(:admin_user).ability.can?(:view_email, Address)).to be true
  end
end
