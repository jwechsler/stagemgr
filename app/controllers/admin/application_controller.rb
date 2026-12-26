class Admin::ApplicationController < ApplicationController
  # Declared in the base class so it runs before any filter a controller adds
  # with before_action. A controller must not use prepend_before_action: that
  # would run its filter ahead of the login check.
  before_action :require_admin_login

  # Declared here, after the login check, so it wraps every filter and action
  # a controller adds.
  around_action :answer_theater_user_alike_for_missing_records

  # Every admin action is expected to make an authorization check
  # (authorize!, authorize_resource or load_and_authorize_resource). cancancan
  # looks after the action has run, so the handler below decides what a
  # missing check does.
  check_authorization

  rescue_from CanCan::AccessDenied do |_exception|
    if current_user.nil?
      # User session has expired, redirect to the login page
      redirect_to_login
    else
      # User is logged in but does not have permission
      flash[:alert] = 'You are not authorized to access this page.'
      redirect_to root_path
    end
  end

  # An action finished without an authorization check. It is always logged and
  # reported. With config.x.authorization_check_report_only set (production)
  # the response the action built is left as it is, because the action's work
  # is already done and an error answer would invite a retry. Everywhere else
  # the error is raised, so a spec or a developer sees it at once.
  rescue_from CanCan::AuthorizationNotPerformed do |exception|
    report_missing_authorization_check(exception)
    raise exception unless authorization_check_report_only?
  end

  protected

  def require_admin_login
    return if current_user

    if request.format.html? && !request.xhr?
      redirect_to_login
    else
      head :unauthorized
    end
  end

  # A theater user gets the same answer for a record that does not exist as
  # for one that belongs to another theater, so the answer says nothing about
  # which ids are in use. Staff see a missing record reported as before.
  def answer_theater_user_alike_for_missing_records
    yield
  rescue ActiveRecord::RecordNotFound
    raise unless current_user&.is_theater_user?

    raise CanCan::AccessDenied
  end

  def redirect_to_login
    flash[:alert] = 'Your session has expired. Please log in again.'
    store_return_location
    redirect_to login_path
  end

  # Only the literal setting counts: config.x answers an unset key with an
  # empty (truthy) options object.
  def authorization_check_report_only?
    Rails.configuration.x.authorization_check_report_only == true
  end

  def report_missing_authorization_check(exception)
    Rails.logger.error("Authorization check missing: #{self.class.name}##{action_name} " \
                       "(#{request.request_method} #{request.path})")
    ExceptionNotifier.notify_exception(exception, env: request.env) if defined?(ExceptionNotifier)
  rescue StandardError => e
    # Reporting must never replace the response the action already built.
    Rails.logger.error("Authorization check report failed: #{e.class}: #{e.message}")
  end

  # Remembers the admin page a logged-out visitor asked for, so login returns
  # to it. Only a page the browser can be sent back to: a full-page GET, not
  # a form post, a datatable's JSON or a script request.
  def store_return_location
    return unless request.get? && request.format.html? && !request.xhr?

    session[:return_to] = request.fullpath
  end

  def permission_denied
    flash[:error] = 'Sorry, you are not allowed to access that page.'
    redirect_to root_url
  end

  def current_ability
    raise CanCan::AccessDenied if current_user.nil?

    current_user.ability
  end

  def find_context
    @context, @rest_path =
      if (self.class == Admin::TheatersController) && params[:id]
        [readable_theaters.find(params[:id])].map { |m| [m, [:admin, m]] }.first
      elsif (self.class == Admin::ProductionsController) && params[:id]
        [readable_productions.find(params[:id])].map { |m| [m, [:admin, m.theater, m]] }.first
      elsif params[:ticket_class_id]
        [TicketClass.find(params[:ticket_class_id])].map { |m| [m, [:admin, m.theater, m.production, m]] }.first
      elsif params[:performance_id]
        [Performance.find(params[:performance_id])].map { |m| [m, [:admin, m.theater, m.production, m]] }.first
      elsif params[:production_id]
        [readable_productions.find(params[:production_id])].map { |m| [m, [:admin, m.theater, m]] }.first
      elsif params[:theater_id]
        [readable_theaters.find(params[:theater_id])].map { |m| [m, [:admin, m]] }.first
      end
    raise ActiveRecord::RecordNotFound if @context.nil?
  end

  # The theaters and productions the user may read: every one for staff, their
  # own for a theater user. Parent records named in an address are looked up
  # through these, so a nested page is found only under a parent the user may
  # see.
  def readable_theaters
    Theater.accessible_by(current_ability, :read)
  end

  def readable_productions
    Production.accessible_by(current_ability, :read)
  end
end
