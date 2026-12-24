require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/datatable_row_id')
require Rails.root.join('spec/support/authorization_stub')

# One example per admin listing that sends DT_RowId (see the shared example).
RSpec.describe Admin::SpecialFeaturesController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let(:record) { SpecialFeature.create!(short_name: 'Captioned', description: 'Open captions', status: SpecialFeature::ACTIVE) }
  let(:record_id) { record.id }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    record
    get :index, format: :json, params: datatable_row_id_params(%w[name description status actions])
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::SpecialOffersController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let(:record_id) { record.id }
  let!(:record) { FactoryBot.create(:percent_off_special_offer, status: SpecialOffer::ACTIVE) }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    get :index, format: :json, params: datatable_row_id_params(%w[code description number_of_uses status expires])
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::TicketClassesController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let(:production) { FactoryBot.create(:production) }
  let!(:record) { FactoryBot.create(:ticket_class, production: production) }
  let(:record_id) { record.id }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    stub_authorization
    get :index, format: :json, params: datatable_row_id_params(%w[class_code class_name], theater_id: production.theater.id, production_id: production.id)
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::ServiceItemTemplatesController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let!(:record) { FactoryBot.create(:service_item_template) }
  let(:record_id) { record.id }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    get :index, format: :json, params: datatable_row_id_params(%w[name description amount facility_fee actions])
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::ResourcedTicketClassesController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let!(:record) { FactoryBot.create(:resourced_ticket_class) }
  let(:record_id) { record.id }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    get :index, format: :json, params: datatable_row_id_params(%w[class_code class_name quantity])
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::UsersController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let(:admin_user) { FactoryBot.create(:admin_user) }
  let(:record_id) { admin_user.id }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
    get :index, format: :json, params: datatable_row_id_params(%w[email last_request logins failed_logins status privs actions])
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

RSpec.describe Admin::ProductionsController, 'listing row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let!(:record) { FactoryBot.create(:production) }
  let(:record_id) { record.id }

  before { allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user)) }

  context 'with the global listing (GlobalProductionDatatable)' do
    before { get :index, format: :json, params: datatable_row_id_params(%w[name theater season status actions]) }

    it_behaves_like 'a datatable whose rows carry DT_RowId'
  end

  context 'with one theater listing (ProductionDatatable)' do
    before do
      get :index, format: :json, params: datatable_row_id_params(%w[name season status actions], theater_id: record.theater.id)
    end

    it_behaves_like 'a datatable whose rows carry DT_RowId'
  end
end

RSpec.describe Admin::AddressesController, 'order history row ids', type: :controller do
  include DatatableRowIdParams

  let(:rows) { response.parsed_body['data'] }
  let!(:record) { FactoryBot.create(:ticket_order) }
  let(:record_id) { record.id }

  before do
    allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
    get :show, format: :json, params: datatable_row_id_params(%w[order created status description amount], id: record.address.id)
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end

# Flex pass order history: the pass-payment scope is stubbed, since the key
# under test is built in #data.
RSpec.describe FlexPassOrdersDatatable, 'row ids' do
  include DatatableRowIdParams

  let(:admin) { FactoryBot.create(:admin_user) }
  let!(:record) { FactoryBot.create(:ticket_order) }
  let(:record_id) { record.id }
  let(:params) { ActionController::Parameters.new(datatable_row_id_params(%w[order created description amount status])) }
  let(:view_context) do
    controller = ApplicationController.new
    controller.request = ActionController::TestRequest.create(ApplicationController)
    controller.view_context
  end
  let(:rows) do
    datatable = described_class.new(params, view_context: view_context, current_user: admin)
    allow(datatable).to receive(:get_raw_records).and_return(Order.where(id: record.id))
    datatable.as_json[:data].map { |row| row.stringify_keys }
  end

  it_behaves_like 'a datatable whose rows carry DT_RowId'
end
