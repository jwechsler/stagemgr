# Buildings and the facts patrons need to visit them. Locations are never
# destroyed from the admin: venues and visit blocks hang off them.
class Admin::LocationsController < Admin::ApplicationController
  load_and_authorize_resource

  def index
    @locations = @locations.includes(:venues, :visit_blocks).order(home: :desc, name: :asc)
  end

  def show
    @visit_blocks = @location.visit_blocks.includes(:venues)
  end

  def new; end

  def edit; end

  def create
    if @location.save
      flash[:notice] = 'Location was successfully created.'
      redirect_to admin_location_path(@location)
    else
      render action: 'new'
    end
  end

  def update
    if @location.update(location_params)
      flash[:notice] = 'Location was successfully updated.'
      redirect_to admin_location_path(@location)
    else
      render action: 'edit'
    end
  end

  private

  def location_params
    params.require(:location).permit(:name, :street_address, :city_state_zip, :pickup_point,
                                     :pickup_window_text, :doors_open_minutes_before, :home)
  end
end
