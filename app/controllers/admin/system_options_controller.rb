class Admin::SystemOptionsController < Admin::ApplicationController
  def index
    authorize! :view_system_options, UserSession
  end
end
