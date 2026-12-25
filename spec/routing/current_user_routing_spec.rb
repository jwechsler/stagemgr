require 'rails_helper'

# The current_user namespace holds a logged-in user's own home page and
# account settings and nothing else. Theaters, productions and users are
# managed under Admin::, and order entry has its own lookups.
RSpec.describe 'current_user and retired lookup routes', type: :routing do
  it 'routes the account page, its edit form and its update' do
    expect(get: '/current_user/account').to route_to('current_user/accounts#show')
    expect(get: '/current_user/account/edit').to route_to('current_user/accounts#edit')
    expect(patch: '/current_user/account').to route_to('current_user/accounts#update')
    expect(put: '/current_user/account').to route_to('current_user/accounts#update')
  end

  it 'routes nothing else for the account' do
    expect(get: '/current_user/account/new').not_to be_routable
    expect(post: '/current_user/account').not_to be_routable
    expect(delete: '/current_user/account').not_to be_routable
  end

  it 'routes no theaters, productions, performances or users under current_user' do
    %w[
      /current_user/theaters /current_user/theaters/new /current_user/theaters/1
      /current_user/theaters/1/productions /current_user/theaters/1/productions/new
      /current_user/theaters/1/productions/2 /current_user/theaters/1/productions/2/performances
      /current_user/theaters/1/productions/2/performances/3 /current_user/users /current_user/users/1
    ].each do |path|
      expect(get: path).not_to be_routable
    end
    expect(post: '/current_user/theaters').not_to be_routable
    expect(patch: '/current_user/theaters/1').not_to be_routable
    expect(delete: '/current_user/theaters/1').not_to be_routable
    expect(post: '/current_user/theaters/1/productions').not_to be_routable
    expect(patch: '/current_user/theaters/1/productions/2').not_to be_routable
    expect(delete: '/current_user/theaters/1/productions/2').not_to be_routable
  end

  it 'routes no admin auto_complete lookups' do
    %w[
      /admin/auto_complete /admin/auto_complete/new /admin/auto_complete/1 /admin/auto_complete/1/edit
      /admin/auto_complete/production_code /admin/auto_complete/performance_code
      /admin/auto_complete/ticket_class_code /admin/auto_complete/address
    ].each do |path|
      expect(get: path).not_to be_routable
    end
    expect(post: '/admin/auto_complete').not_to be_routable
    expect(patch: '/admin/auto_complete/1').not_to be_routable
    expect(delete: '/admin/auto_complete/1').not_to be_routable
  end

  it 'has only the account actions and the home page in the current_user namespace' do
    routed = Rails.application.routes.routes.filter_map do |route|
      controller = route.defaults[:controller].to_s
      "#{controller}##{route.defaults[:action]}" if controller.start_with?('current_user')
    end

    expect(routed.uniq).to match_array(%w[current_user/accounts#show current_user/accounts#edit
                                          current_user/accounts#update])
    expect(get: '/').to route_to('current_user/accounts#show')
  end

  it 'has no route to a controller named auto_complete' do
    controllers = Rails.application.routes.routes.map { |route| route.defaults[:controller].to_s }

    expect(controllers.grep(/auto_complete/)).to be_empty
  end

  it 'keeps the order-entry lookups that replace them' do
    %w[production_production_code performance_performance_code ticket_line_item_ticket_class_code
       special_offer_special_offer_code].each do |name|
      expect(get: "/admin/ticket_orders/autocomplete_#{name}")
        .to route_to("admin/ticket_orders#autocomplete_#{name}")
    end
    expect(get: '/admin/addresses/autocomplete_address').to route_to('admin/addresses#autocomplete_address')
  end

  it 'has no controllers behind the retired routes' do
    %w[
      CurrentUser::TheatersController CurrentUser::ProductionsController CurrentUser::UsersController
      Admin::AutoCompleteController
    ].each do |name|
      expect(name.safe_constantize).to be_nil
    end
    expect('CurrentUser::AccountsController'.safe_constantize).to be_present
  end
end
