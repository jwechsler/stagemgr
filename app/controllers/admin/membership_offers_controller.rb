class Admin::MembershipOffersController < Admin::ApplicationController
  include ReturnsToOrigin

  load_and_authorize_resource except: %i[autocomplete_tag search resolve_group]
  before_action :remove_empty_card_files, only: %i[create update]

  def autocomplete_tag
    authorize! :read, MembershipOffer
    term = params[:term].to_s
    names = MembershipOfferTag.where('name LIKE ?', "#{term}%")
                              .order(:name).limit(20).pluck(:name).uniq
    render json: names
  end

  # Offer-picker typeahead endpoints (reports page; Membership Analysis
  # passes scope=analysis to include inactive offers).
  def search
    authorize! :read, MembershipOffer
    render json: offer_search.search(params[:q])
  end

  def resolve_group
    authorize! :read, MembershipOffer
    render json: offer_search.resolve_group(params[:group_key])
  end

  def index
    respond_to do |format|
      format.html
      format.json do
        params.permit!
        render json: MembershipOfferDatatable.new(params, view_context: view_context)
      end
    end
  end

  def show; end

  def new
    @membership_offer = MembershipOffer.new
  end

  def edit; end

  def create
    @membership_offer = MembershipOffer.new(membership_offer_params)
    if @membership_offer.save
      redirect_to [:admin, @membership_offer], notice: 'Successfully created membership offer.'
    else
      render action: 'new'
    end
  end

  def update
    if @membership_offer.update(membership_offer_params)
      redirect_to return_to_path(admin_membership_offer_path(@membership_offer)),
                  success: 'Successfully updated membership offer.'
    else
      render action: 'edit'
    end
  end

  def destroy
    @membership_offer.destroy
    redirect_to admin_membership_offers_url, notice: 'Successfully destroyed membership offer.'
  end

  private

  def offer_search
    analysis = params[:scope] == 'analysis'
    OfferSearch.new(current_ability, 'membership', include_inactive: analysis, aggregates: analysis)
  end

  def membership_offer_params
    params.require(:membership_offer).permit(:name, :email_html, :html_description, :use_ticket_class_code,
                                             :use_member_friend_code, :tickets_per_performance,
                                             :myemma_group, :on_sale, :trial_period,
                                             :restricted_to_first_time, :max_cycles_if_gift, :status, :price_id,
                                             :max_festival_tickets_in_advance, :tag_names, :membership_type,
                                             *MembershipOffer::CARD_ARTWORK_PARAMS)
  end

  # A file field left empty submits a blank string; without this, saving the
  # form would try to attach nothing and detach the existing artwork.
  def remove_empty_card_files
    sub = params[:membership_offer]
    return unless sub

    MembershipOffer::CARD_ARTWORK_PARAMS.each { |key| sub.delete(key) if sub[key].blank? }
  end
end
