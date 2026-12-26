class Admin::AddressesController < Admin::ApplicationController
  # New and Create are checked before the record is built from the form.
  before_action(only: %i[new create]) { authorize! :create, Address }
  load_and_authorize_resource

  respond_to :html, :json

  # GET /admin/addresses
  # GET /admin/addresses.xml
  def index
    respond_to do |format|
      format.html # index.html.erb
      format.json do
        params.permit!
        render json: AddressDatatable.new(params, current_user: current_user)
      end
    end
  end

  # GET /admin/addresses/1
  # GET /admin/addresses/1.xml
  def show
    respond_to do |format|
      format.html # show.html.erb
      format.json do
        params.permit!
        render json: AddressesOrdersDatatable.new(params, current_user: current_user, address: @address)
      end
    end
  end

  # GET /admin/addresses/new
  # GET /admin/addresses/new.xml
  def new
    respond_to do |format|
      format.html # new.html.erb
      format.xml  { render :xml => @address }
    end
  end

  # GET /admin/addresses/1/edit
  def edit; end

  # POST /admin/addresses
  # POST /admin/addresses.xml
  def create
    match = @address.find_original
    if !match.nil? then
      match.update_from(@address)
      @address = match
      notice = "Merged with existing audience member"
    else
      notice = "Audience member successfully created."
    end
    respond_to do |format|
      if @address.save
        format.html do
          flash.keep
          redirect_to(admin_address_path(@address), :success => notice)
        end
        format.xml  { render :xml => :admin_address, :status => :created, :location => @address }
      else
        format.html { render :action => "new" }
        format.xml  { render :xml => @address.errors, :status => :unprocessable_entity }
      end
    end
  end

  # PUT /admin/addresses/1
  # PUT /admin/addresses/1.xml
  def update
    @address.update(address_params)
    #  @address.address_tags = Array.new
    #  params[:address][:address_tags_attributes].each_pair {
    #      |k, v|
    #    @address.address_tags << AddressTag.new(v)
    #  }
    # @address.address_tags.build(params[:address][:address_tags_attributes])
    #    @address.address_tags << params[:address][:address_tags_attributes]
    match = @address.find_original
    if !match.nil? then
      # A true merge: field-copying alone (the old behavior) left the edited
      # record and all of its orders behind as a permanent duplicate.
      begin
        # Staff saving the form settle a donor-system review on either record;
        # a theater user's save leaves the review for staff.
        match.merge_and_purge(@address, clear_lgl_review: !current_user.is_theater_user?)
        @address = match
        queue_lgl_link_after_merge(match)
        notice = "Updated data merged with existing audience member"
      rescue StandardError => e
        Rails.logger.warn("Admin address merge failed for ##{@address.id} -> ##{match.id}: #{e.message}")
        notice = "Audience member was successfully updated. (Merge with existing record ##{match.id} failed and will be retried automatically.)"
      end
    else
      notice = "Audience member was successfully updated."
    end
    respond_to do |format|
      if @address.save

        format.html do
          flash.keep
          redirect_to(admin_address_path(@address), :success => notice)
        end
        format.xml  { head :ok }
      else
        format.html { render :action => "edit" }
        format.xml  { render :xml => @address.errors, :status => :unprocessable_entity }
      end
    end
  end

  # DELETE /admin/addresses/1
  # DELETE /admin/addresses/1.xml
  def destroy
    @address = Address.find(params[:id])
    unless @address.destroy
      flash[:error] = @address.errors.full_messages.to_sentence
      return redirect_to(admin_address_path(@address))
    end

    respond_to do |format|
      format.html { redirect_to(admin_addresses_url) }
      format.xml  { head :ok }
    end
  end

  # POST /admin/addresses/1/lgl_sync
  # Only queues the sync; never calls Little Green Light in the request.
  def lgl_sync
    unless Lgl.enabled?
      return redirect_to(admin_address_path(@address), alert: 'Little Green Light is not configured')
    end

    Resque.enqueue(LglSyncAddressJob, @address.id, LglSyncAddressJob::MANUAL_TRIGGER)
    redirect_to(admin_address_path(@address), notice: 'Queued a sync with Little Green Light')
  end

  # Order entry's patron lookup, over the patrons the user may read.
  def autocomplete_address
    _, first_name, _, last_name = Address.parse_name(params[:term])
    last_name = first_name if last_name.blank?
    first_name = "" if first_name.nil?
    readable = Address.accessible_by(current_ability, :read)

    if first_name.blank? || last_name.eql?(first_name)
      if last_name.eql?(first_name)
        addresses = readable.where("search_name like ? or last_first_name like ?", (last_name + '%').upcase,
                                   (last_name + '%').upcase).order("addresses.last_name, addresses.first_name, addresses.id").limit(7)
      else
        addresses = readable.where("search_name like ? or last_first_name like ?", (first_name + last_name + '%').upcase,
                                   (last_name + first_name + '%').upcase).order("addresses.last_name, addresses.first_name, addresses.id").limit(7)
      end
    else
      addresses = readable.where("(first_name like ?) AND (last_name like ?)",
                                 "#{first_name}%",
                                 "#{last_name}%").order("addresses.last_name, addresses.first_name, addresses.id").limit(15)
    end
    render :json => addresses.to_a.uniq { |a| [a.first_name, a.last_name, a.email] }.map { |a|
      member_code = a.is_current_member? ? a.current_membership.member_code : nil
      label = a.full_name
      label += " [MEMBER]" unless member_code.nil?
      label += " #{a.line1} #{a.city} #{a.zipcode}" if a.line1.present?
      label += " #{a.email}" if a.email.present?
      attended = attended_productions(a).uniq.sort { |a, b|
        b.closing_at <=> a.closing_at
      }[0..9].map { |p| "<div class=\"small-6 columns quick-lookup-history\">#{p.name}</div>" }.join(' ')
      { :id => a.id,
        :label => label,
        :value => a.full_name,
        :full_name => a.full_name,
        :email => a.email,
        :line1 => a.line1,
        :line2 => a.line2,
        :city => a.city,
        :state => a.state,
        :zipcode => a.zipcode,
        :phone => a.phone,
        :member_code => member_code,
        :tags => [],
        :attended => attended }
    }
  end

  # Tag labels offered while typing a tag; a theater user is offered the
  # labels in use at their own theaters.
  def autocomplete_tag
    tags = AddressTag.order(:tag_label).select('tag_label').where("tag_label like :tl", tl: "#{params[:term]}%")
    if current_user.is_theater_user?
      tags = tags.where(theater_id: current_user.theater_ids).where.not(tag_label: AddressTag::STAFF_ONLY_LABELS)
    end
    render :json => tags.uniq.map { |t| t.tag_label }
  end

  private

  # The productions shown beside a looked-up patron: for a theater user, those
  # of their own theaters.
  def attended_productions(address)
    return address.productions unless current_user.is_theater_user?

    address.productions.where(theater_id: current_user.theater_ids)
  end

  # merge_and_purge already queues the merge sync for a keeper with an LGL ID.
  # A keeper with none still gets one run, as before, which links it by
  # external id or email (or creates its constituent).
  def queue_lgl_link_after_merge(keeper)
    return unless Lgl.enabled? && keeper.lgl_id.blank?

    Resque.enqueue(LglSyncAddressJob, keeper.id, LglSyncAddressJob::MERGE_TRIGGER)
  rescue StandardError => e
    Rails.logger.error("[LGL] could not queue the merge sync of ##{keeper.id}: #{e.class}: #{e.message}")
  end

  def address_params
    permitted = params.require(:address).permit(:full_name, :line1, :line2, :city, :state, :zipcode, :email, :phone, :street_number, :address_tags_attributes, :_destroy, :vip, :placeholder, :photo,
                                                address_tags_attributes: [:tag_label, :theater_id, :tag_value, :_destroy, :id])
    if current_user.is_theater_user? && permitted.key?(:address_tags_attributes)
      permitted[:address_tags_attributes] = theater_user_tag_entries(permitted[:address_tags_attributes])
    end
    permitted
  end

  # The tag entries of a posted patron form that a theater user may save:
  # those that add, change or remove a tag of one of their own theaters. Every
  # other entry is left out without an error, so the rest of the form saves
  # and the tags it named stay as they were.
  def theater_user_tag_entries(posted)
    entries = posted_tag_entries(posted)
    ids = entries.filter_map { |entry| entry[:id].presence }
    stored = AddressTag.where(address_id: params[:id], id: ids).index_by(&:id)
    theater_ids = current_user.theater_ids
    entries.select { |entry| theater_user_tag_entry?(entry, stored, theater_ids) }
  end

  # Nested attributes arrive as a list, as a hash keyed by position, or as one
  # entry on its own.
  def posted_tag_entries(posted)
    entries = if posted.respond_to?(:values)
                posted.key?(:id) || posted.key?(:tag_label) ? [posted] : posted.values
              else
                Array(posted)
              end
    entries.select { |entry| entry.respond_to?(:key?) }
  end

  def theater_user_tag_entry?(entry, stored, theater_ids)
    return false if AddressTag.staff_only_label?(entry[:tag_label])

    tag = nil
    if entry[:id].present?
      tag = stored[ActiveModel::Type::Integer.new.cast(entry[:id])]
      return false if tag.nil? || tag.staff_only? || theater_ids.exclude?(tag.theater_id)
    end
    # A new tag names one of their theaters; a stored tag may leave it unsaid.
    return tag.present? unless entry.key?(:theater_id)

    theater_ids.include?(ActiveModel::Type::Integer.new.cast(entry[:theater_id]))
  end
end
