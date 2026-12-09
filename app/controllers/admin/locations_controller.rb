# Buildings and the facts patrons need to visit them. Locations are never
# destroyed from the admin: venues and visit blocks hang off them.
class Admin::LocationsController < Admin::ApplicationController
  # The email preview only reads the location; CanCan would otherwise ask
  # for an :email_preview ability no role has.
  load_and_authorize_resource except: :email_preview

  # The preview is staff-entered markdown, in which raw HTML passes through,
  # served from the admin origin: sandboxed, no scripts, even opened directly.
  EMAIL_PREVIEW_CSP = "sandbox; default-src 'none'; img-src * data:; style-src 'unsafe-inline'; font-src *".freeze

  def index
    @locations = @locations.includes(:venues, :visit_blocks).order(home: :desc, name: :asc)
  end

  def show
    @visit_blocks = @location.visit_blocks.includes(:venues)
  end

  # The patron's email for a sample order at one of this location's venues,
  # as the whole response body. Nothing is saved or sent.
  def email_preview
    @location = Location.find(params[:id])
    authorize! :read, @location
    response.headers['Content-Security-Policy'] = EMAIL_PREVIEW_CSP
    kind = params[:kind].to_s
    unless LocationEmailPreview::KINDS.include?(kind)
      return render plain: 'Choose a confirmation or reminder preview.', status: :bad_request
    end

    render_email_preview(kind)
  end

  def new; end

  def edit; end

  def create
    previous_home = Location.home
    if @location.save
      flash[:notice] = saved_notice('Location was successfully created.', previous_home)
      redirect_to admin_location_path(@location)
    else
      render action: 'new'
    end
  end

  def update
    previous_home = Location.home
    if @location.update(location_params)
      flash[:notice] = saved_notice('Location was successfully updated.', previous_home)
      redirect_to admin_location_path(@location)
    else
      render action: 'edit'
    end
  end

  private

  # The notice, plus a line naming both buildings when the save moved home.
  def saved_notice(notice, previous_home)
    return notice unless previous_home && previous_home != @location && @location.home?

    "#{notice} Home location moved from #{previous_home.name} to #{@location.name}."
  end

  def render_email_preview(kind)
    html = LocationEmailPreview.render(@location, params[:venue_id], kind, current_user.email)
    render body: html, content_type: 'text/html'
  rescue LocationEmailPreview::Error => e
    render plain: e.message, status: :unprocessable_entity
  rescue ActiveRecord::RecordNotFound
    render plain: 'That venue is not at this location.', status: :not_found
  end

  def location_params
    params.require(:location).permit(:name, :street_address, :city_state_zip, :pickup_point,
                                     :pickup_window_text, :doors_open_minutes_before, :home)
  end
end
