# For controller specs that are about something other than permissions.
#
#   require Rails.root.join('spec/support/authorization_stub')
#   before { stub_authorization }
#
# Every authorize! passes. The admin controllers also check, after each
# action, that authorize! was called; a plain stub would hide the call from
# that check, so this one records it the way cancancan does.
module AuthorizationStub
  def stub_authorization
    allow(controller).to receive(:authorize!) do |*|
      controller.instance_variable_set(:@_authorized, true)
    end
  end
end

RSpec.configure { |config| config.include AuthorizationStub, type: :controller }
