module SampleEmails
  # Visit block form: a confirmation for a sample production at one of the
  # location's venues, carrying the form's draft of the block. The draft is
  # saved inside the same rolled-back transaction as the order (see
  # SpecialFeatureEmail), so the block, its venue selection and its position
  # are all back as they were afterwards. A digital ticket block is sent with
  # a digital-ticket order, so the sample shows the block as patrons get it:
  # its title and text, then the order's QR code as the mail's inline image.
  # Any other kind, a non-digital ticket block included, is sent with an
  # in-person box office pickup order, which shows a non-digital block.
  class VisitBlockEmail < Base
    self.email_name = 'confirmation email'

    def self.authorized?(ability, context)
      context_location(context).present? && ability.can?(:update, VisitBlock)
    end

    def self.context_location(context)
      Location.find_by(id: context[:location_id]) if context[:location_id].present?
    end

    def deliver!
      ActiveRecord::Base.transaction do
        block = sample_block
        order = SampleOrderBuilder.build_sample_order(default_theater, recipient, { venue_id: preview_venue(block).id },
                                                      digital_ticket: block.digital_ticket?)
        OrderMailer.ticket_confirmation(order).deliver_now
        raise ActiveRecord::Rollback
      end
    end

    private

    def location
      @location ||= Location.find(params[:location_id])
    end

    # Unvalidated, like SpecialFeatureEmail's draft: a half-written block still
    # previews.
    def sample_block
      block = draft_target
      draft = draft_block_params
      block.assign_attributes(draft.slice(:title, :body))
      block.save!(validate: false)
      # Saving without validation skips the model's own venue_scope handling
      # (a before_validation callback), so apply it here. On a saved block the
      # ids writer replaces the join rows at once, inside this transaction.
      block.venue_ids = draft_venue_ids(draft)
      block
    end

    def draft_target
      if params[:visit_block_id].present?
        location.visit_blocks.find(params[:visit_block_id])
      else
        location.visit_blocks.build(kind: draft_kind)
      end
    end

    def draft_kind
      kind = params.dig(:visit_block, :kind)
      VisitBlock::VISIT_BLOCK_KINDS.include?(kind) ? kind : VisitBlock::TEXT
    end

    # Only this location's venues: an unvalidated save would otherwise accept any.
    def draft_venue_ids(draft)
      return [] unless draft[:venue_scope] == VisitBlock::SOME_VENUES

      location.venues.where(id: Array(draft[:venue_ids]).compact_blank).pluck(:id)
    end

    # The first of the draft's venues by name, or the location's first when
    # the block applies to all of them.
    def preview_venue(block)
      chosen = location.venues.where(id: block.venue_ids).order(:name).first
      chosen || location.venues.order(:name).first ||
        raise(Error, 'Add a venue to this location first, so the sample has somewhere to be.')
    end

    def draft_block_params
      params.require(:visit_block).permit(:title, :kind, :body, :venue_scope, venue_ids: [])
    end
  end
end
