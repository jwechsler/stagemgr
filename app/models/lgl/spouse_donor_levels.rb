# frozen_string_literal: true

module Lgl
  # Gives each donor's spouse the donor's levels, so staff greet either of
  # them properly whoever makes the reservation. Run by LglDonorImport after
  # its own pass over the rows.
  #
  # It lists every LGL constituent with its relationships once
  # (Lgl::Client#constituents_with_relationships: a handful of requests,
  # whatever the number of donors). Then, for each donor with a level (file
  # order, each LGL id once), it follows every relationship named in
  # SPOUSE_RELATIONSHIPS to the related constituent. A spouse that is only a
  # name on the donor's record (spouse_name, no linked record) is ignored.
  # The spouse's customer is the one address tagged with the spouse's LGL id,
  # else the live address named by the spouse's External constituent ID.
  #
  #   customer already seen (the spouse's own row, or an earlier donor's
  #   spouse)                       -> left alone: their own row wins, and
  #                                    the first donor applied wins
  #   customer not seen             -> given the donor's two tiers
  #   no customer                   -> the spouse's LGL id is returned as
  #                                    unplaced (it goes to LGL matching)
  #   organisation, or not in LGL   -> ignored
  #
  # Never writes to LGL and never creates a customer. Any error (Lgl::Error,
  # including rate limiting, a network failure or a failed save) stops the
  # pass and is reported as failed, so the import keeps the levels it cannot
  # check. LGL not enabled: nothing happens.
  class SpouseDonorLevels
    SPOUSE_RELATIONSHIPS = ['Spouse/Partner'].freeze
    NUMERIC = /\A\d+\z/

    # +lgl_id+ is a string; the tiers are strings or nil.
    Donor = Data.define(:lgl_id, :last_tier, :current_tier) do
      def level?
        [last_tier, current_tier].any?(&:present?)
      end
    end

    # +counts+: :spouse_updated / :spouse_unchanged. +seen_ids+: the customer
    # ids given a level by this pass. +unplaced_lgl_ids+: spouses with no
    # customer. +failed+: the pass stopped on an error.
    Result = Data.define(:counts, :seen_ids, :unplaced_lgl_ids, :failed) do
      def failed?
        failed
      end
    end

    # +donors+: Donor objects in file order; those without a level are left
    # out. +seen_ids+: customer ids that got tiers from their own row (not
    # modified). +client+: an Lgl::Client (defaults to Lgl.client).
    def self.call(donors, seen_ids:, client: nil)
      donors = Array(donors).select(&:level?).uniq(&:lgl_id)
      return new(seen_ids, client).result(failed: false) if donors.empty? || !Lgl.enabled?

      new(seen_ids, client).run(donors)
    end

    def initialize(seen_ids, client)
      @seen_ids = Set.new(seen_ids)
      @client = client
      @applied_ids = Set.new
      @unplaced = []
      @counts = Hash.new(0)
    end

    def run(donors)
      @constituents = client.constituents_with_relationships.to_a.index_by { |constituent| constituent['id'].to_s }
      donors.each { |donor| apply_to_spouses(donor) }
      Rails.logger.info("[LGL] spouse donor levels: #{@counts.to_h} unplaced=#{@unplaced.uniq.size}")
      result(failed: false)
    rescue StandardError => e
      Rails.logger.error("[LGL] spouse donor levels stopped: #{e.class}: #{e.message}")
      result(failed: true)
    end

    def result(failed:)
      Result.new(counts: @counts.to_h, seen_ids: @applied_ids.dup, unplaced_lgl_ids: @unplaced.uniq, failed: failed)
    end

    private

    def client
      @client ||= Lgl.client
    end

    def apply_to_spouses(donor)
      constituent = @constituents[donor.lgl_id]
      return if constituent.nil? || Lgl.organisation?(constituent)

      spouse_ids(constituent, donor.lgl_id).each { |spouse_id| apply_to_spouse(spouse_id, donor) }
    end

    # The LGL ids of the donor's linked spouses. The relationship appears on
    # both spouses' records, so either end may be the donor.
    def spouse_ids(constituent, donor_id)
      Array(constituent['relationships']).filter_map do |relationship|
        next unless spouse?(relationship)

        related = relationship['related_constituent_id'].to_s.strip
        next unless NUMERIC.match?(related)

        related == donor_id ? relationship['constituent_id'].to_s.strip.presence : related
      end.uniq - [donor_id]
    end

    def spouse?(relationship)
      return false unless relationship.is_a?(Hash)

      name = relationship['name'].to_s.strip
      SPOUSE_RELATIONSHIPS.any? { |spouse| spouse.casecmp?(name) }
    end

    def apply_to_spouse(spouse_id, donor)
      address = tagged_address(spouse_id)
      return apply_tiers(address, donor) if address

      constituent = @constituents[spouse_id]
      return if constituent.nil? || Lgl.organisation?(constituent)

      address = Lgl::Reconciler.live_external_address(constituent)
      address ? apply_tiers(address, donor) : @unplaced << spouse_id
    end

    def tagged_address(spouse_id)
      tagged = Lgl::Reconciler.tagged_addresses(spouse_id)
      tagged.first if tagged.one?
    end

    def apply_tiers(address, donor)
      return if @seen_ids.include?(address.id)

      @seen_ids << address.id
      @applied_ids << address.id
      outcome = LglDonorImport.apply_tiers(address, donor.last_tier, donor.current_tier)
      @counts[:"spouse_#{outcome}"] += 1
    end
  end
end
