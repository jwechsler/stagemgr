class ApplicationController < ActionController::Base
  helper :all
  helper_method :current_user_session, :current_user, :logged_in?, :current_user_is_admin?, :payment_types_for,
                :backend_user?

  # What a visitor who is not logged in sees instead of an unexpected error's text.
  GENERIC_ERROR_MESSAGE = 'Something went wrong. Please try again or contact the box office.'.freeze

  # What anyone sees when a form is posted from a page whose token is no longer current.
  OUT_OF_DATE_PAGE_MESSAGE = 'Your page was out of date. Please try again.'.freeze

  # RAILS_RAISE_ERRORS disables the global rescue so the real exception (with
  # backtrace) surfaces in test runs instead of collapsing into a redirect loop.
  rescue_from StandardError, with: :handle_exception unless Rails.env.development? || ENV['RAILS_RAISE_ERRORS'].present?

  # Must stay below the StandardError rescue: Rails tries handlers last-declared
  # first, so declared above it this was shadowed and every denial was mailed
  # to ExceptionNotifier as an unexpected error.
  rescue_from CanCan::AccessDenied do |exception|
    respond_to do |format|
      format.json { head :forbidden, content_type: 'text/html' }
      format.html { redirect_to main_app.root_url, notice: exception.message }
      format.js   { head :forbidden, content_type: 'text/html' }
    end
  end

  # A form posted without a current authenticity token: the page it came from
  # was loaded before the session changed (a login, a logout, a long wait).
  # Declared below the StandardError rescue so this handler is the one used.
  # It asks for another try and files no error report.
  rescue_from ActionController::InvalidAuthenticityToken, with: :handle_out_of_date_page

  attr_accessor :markdown

  def payment_types_for(order, frontend = true)
    types = order.valid_payment_types_for(current_user)
    if frontend
      types.select { |t| t.allow_for_public? }
    else
      types
    end
  end

  def backend_user?
    current_user && (current_user.is_administrator? || current_user.is_box_office_user?)
  end

  def method_missing(method, *args, &)
    begin
      method_name = method.to_s
      if method_name =~ /^find_/
        match_data = method_name.match(/^find_(.*)$/)
        model_name = match_data[1]
        model_class = model_name.classify.constantize
        param_id = :"#{model_name}_id"
        found_model = if params[param_id]
                        model_class.find(params[param_id])
                      elsif params[:id]
                        model_class.find(params[:id])
                      end
        instance_variable_set "@#{model_name}", found_model if found_model
        return
      end
    rescue StandardError
      # just do standard method_missing stuff if we fail
    end
    super
  end

  def current_user
    return @current_user if defined?(@current_user)

    @current_user = current_user_session && current_user_session.record
  end

  def parse_date_param(key, default:)
    return default if params[key].blank?

    Date.parse(params[key])
  rescue ArgumentError, TypeError
    default
  end

  def index
    render '/general/unavailable', status: :not_found
  end

  protected

  def clear_authlogic_session
    sess = current_user_session
    sess.destroy if sess
  end

  def require_login
    return if current_user

    respond_to do |format|
      format.html do
        session[:return_to] = request.fullpath
        flash[:error] = 'You must be logged in to access this page'
        redirect_to new_user_session_path
      end
      format.xml do
        user = User.new
        user.errors.add(:base, 'Authentication is required.')
        render xml: user.errors, status: :unauthorized
      end
    end
  end

  def current_user_session
    return @current_user_session if defined?(@current_user_session)

    @current_user_session = UserSession.find
  end

  private

  def handle_exception(exception)
    # Log the exception
    Rails.logger.error "Exception: #{exception.message}"
    Rails.logger.error exception.backtrace.join("\n")

    # Notify an external service (optional). exception_notification is bundled
    # for :production and :test only; the rescue_from above already skips
    # development, so the guard is belt-and-braces against a NameError raised
    # inside the rescue handler itself.
    ExceptionNotifier.notify_exception(exception, env: request.env) if defined?(ExceptionNotifier)

    # Only logged-in staff see the exception text
    flash[:error] =
      if logged_in_for_error_message?
        "An unexpected error occurred at #{request.fullpath}: #{exception.message}. An error report has been filed with the administrator"
      else
        GENERIC_ERROR_MESSAGE
      end

    if referer_safe_after_error?
      redirect_back(fallback_location: root_path)
    else
      redirect_to root_path
    end
  end

  # Sends a full-page request back to the page the form was on, to be loaded
  # again; a script or JSON request gets the message as JSON. A form shown again
  # by a failed POST may be at an address that only answers POST; then the
  # visitor goes to the root page, or to the login page when not logged in (the
  # root page would send them there with its own message in place of this one).
  def handle_out_of_date_page(_exception)
    Rails.logger.info "Out-of-date page: #{request.request_method} #{request.path}"

    if request.xhr? || request.format.json?
      render json: { error: OUT_OF_DATE_PAGE_MESSAGE }, status: :unprocessable_entity
    else
      flash[:error] = OUT_OF_DATE_PAGE_MESSAGE
      redirect_to(referer_loads_with_get? ? request.referer : out_of_date_page_fallback)
    end
  end

  def out_of_date_page_fallback
    logged_in_for_error_message? ? root_path : new_user_session_path
  end

  # The session lookup can itself be what failed (database down), and must not
  # raise again inside the error handler.
  def logged_in_for_error_message?
    current_user.present?
  rescue StandardError
    false
  end

  # Only go back to a referer on this host (never send someone to a foreign
  # site from an error page, and never raise UnsafeRedirectError here once
  # raise_on_open_redirects is on), and not to the page that just failed,
  # which would loop.
  def referer_safe_after_error?
    same_host_referer? && URI.parse(request.referer).path != request.path
  end

  # A form's page may have the address the form posts to (a page that posts
  # to itself); loading it again is a GET, so the same-path rule above is not
  # needed for it.
  def same_host_referer?
    return false if request.referer.blank?

    URI.parse(request.referer).host == request.host
  rescue URI::InvalidURIError
    false
  end

  # Whether a GET to the referer reaches a page of this app. An address the
  # router cannot judge (a mounted Rack app, a page outside this app's mount
  # point) counts as no.
  def referer_loads_with_get?
    return false unless same_host_referer?

    path = URI.parse(request.referer).path
    mount_point = request.script_name.chomp('/')
    return false unless mount_point.empty? || path == mount_point || path.start_with?("#{mount_point}/")

    page_route?(Rails.application.routes.recognize_path(path.delete_prefix(mount_point), method: :get))
  rescue ActionController::RoutingError
    false
  end

  # A route the router recognises is not always a page:
  # - `resource :user_session` routes GET to a show action that does not exist;
  # - every controller inherits ApplicationController#index, which only says the
  #   page is unavailable;
  # - GET to a POST-only address such as /admin/reports/donations_total matches
  #   the show route, with the action's name as the id.
  def page_route?(route)
    controller = "#{route[:controller]}_controller".camelize.safe_constantize
    return false unless controller&.new&.available_action?(route[:action])
    return false if controller.action_methods.include?(route[:id])

    route[:action] != 'index' || controller.instance_method(:index).owner != ApplicationController
  end

  def store_location
    if is_a?(UserSessionsController)
      # don't store
    elsif request.format == :json
      # don't store
    else
      session[:return_to] = request.fullpath
    end
  end

  # The stored location is taken out of the session before it is used, and a
  # value on another host (a session from before the path-only rule, or a
  # tampered one) is ignored: url_from returns nil for it, so the redirect
  # falls back to default instead of raising on every later request.
  def redirect_back_or_default(default)
    redirect_to(url_from(session.delete(:return_to)) || default)
  end
end
