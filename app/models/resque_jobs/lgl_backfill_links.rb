# frozen_string_literal: true

# LGL backfills: three run by a developer (one-time, repeatable) and the
# donor import's matching. Four modes:
#
# RECONCILE_MODE (default): walks every LGL constituent and applies
# Lgl::Reconciler in local-only mode, so the only writes are local LGL ID and
# LGL Review tags. No LGL writes and no enqueued syncs; the poll and sweep
# take over afterwards. Run with `rake lgl:backfill` (enqueue) or
# `rake lgl:backfill_now` (inline).
#
# LINK_BY_EMAIL_MODE: writes Stagemgr ids into LGL's External Constituent ID.
# For every constituent whose external id is junk (Lgl::Reconciler.junk_kind:
# blank, self-referencing or dead) it looks for the one live, non-placeholder
# address with one of the constituent's emails and the same last name
# (case-insensitive) that carries no other LGL ID. Exactly one -> enqueue
# LglSyncAddressJob with its LINK_TRIGGER (never creates), whose email path adopts the constituent:
# it PATCHes only the external id (never name, street or phone) and tags the
# address. Several, none or no email -> counted only. Run with
# `rake lgl:link_by_email_dry_run` (inline, enqueues nothing) first, then
# `rake lgl:link_by_email`.
#
# REPLICATE_MODE: makes every unlinked LGL constituent a Stagemgr customer.
# Each constituent with a junk external id goes through Lgl::Reconciler (so
# Lgl::ConstituentReplicator links, creates, reviews or skips it), and a junk
# constituent with exactly one tagged address is re-pointed, which also
# catches up addresses created while LGL was read-only. The syncs are
# enqueued STAGGER apart to stay under LGL's rate limit. While LGL is
# read-only only writable (allowlisted) addresses get a sync, enqueued at
# once: any other sync would only spend a GET before skipping its PATCH, and
# the local LGL ID tag is already set. The others are counted as
# :sync_skipped_readonly. Run with
# `rake lgl:replicate_dry_run` (inline, writes nothing) first, then
# `rake lgl:replicate`.
#
# MATCH_MODE: REPLICATE_MODE limited to the given LGL ids (strings) and
# link-only: a constituent is linked to an existing customer or reviewed, never
# created (counted as :not_created). LglDonorImport enqueues it with the rows it
# could not place and the donors' spouses with no customer. Without ids it does nothing: never a full scan. Every
# given id that LGL reports as an organisation is remembered in
# Lgl::KnownOrganisations, so the next import leaves it out. Every given id
# left without a customer (Lgl::UnplacedDonors::OUTCOMES: no email or street,
# no name, no matching customer) replaces the list in Lgl::UnplacedDonors,
# shown on the LGL Sync page; a run that places them all empties it.
#
# Organisations (Lgl.organisation?) are never synced in any mode: the
# reconciler skips them (:org_skipped) and link_by_email counts them as
# [kind, :org_skipped] without matching.
class LglBackfillLinks
  @queue = :maintenance

  include LoggedJob

  RECONCILE_MODE = 'reconcile'
  LINK_BY_EMAIL_MODE = 'link_by_email'
  REPLICATE_MODE = 'replicate'
  MATCH_MODE = 'match'
  # Gap between the replicate run's enqueued syncs (LGL allows 300 requests
  # per 5 minutes).
  STAGGER = 3.seconds
  # Every constituent "updated since" the epoch: the search endpoint is the
  # listing that expands email addresses.
  LINK_SCAN_FROM = Time.utc(1970, 1, 1)

  # +constituent_ids+ is MATCH_MODE's list of LGL ids.
  def self.perform(mode = RECONCILE_MODE, constituent_ids = nil)
    return link_by_email if mode == LINK_BY_EMAIL_MODE
    return replicate if mode == REPLICATE_MODE
    return match(constituent_ids) if mode == MATCH_MODE

    unless Lgl.enabled?
      Lgl.log_disabled('backfill')
      return {}
    end

    reconciler = Lgl::Reconciler.new(reason: 'backfill', local_only: true)
    counts = Hash.new(0)
    Lgl.client.each_constituent { |constituent| counts[reconciler.apply(constituent)] += 1 }
    Rails.logger.info("[LGL] backfill: #{counts.sort.map { |k, v| "#{k}=#{v}" }.join(' ').presence || 'nothing'}")
    counts
  end

  # Counts keyed by [junk kind, outcome], outcome one of :one_match (enqueued
  # unless +dry_run+), :several_matches, :no_match or :no_email.
  def self.link_by_email(dry_run: false)
    unless Lgl.enabled?
      Lgl.log_disabled('link by email')
      return {}
    end

    counts = Hash.new(0)
    # Listed in full before anything is enqueued: the search pages by
    # date_updated, and the enqueued writes bump it.
    Lgl.client.search_updated_since(LINK_SCAN_FROM).to_a.uniq { |c| c['id'] }.each do |constituent|
      kind = Lgl::Reconciler.junk_kind(constituent)
      next if kind.nil?

      if Lgl.organisation?(constituent)
        counts[[kind, :org_skipped]] += 1
        next
      end

      outcome, address = Lgl::ConstituentReplicator.match_by_email(constituent)
      Resque.enqueue(LglSyncAddressJob, address.id, LglSyncAddressJob::LINK_TRIGGER) if address && !dry_run
      counts[[kind, outcome]] += 1
    end
    Rails.logger.info("[LGL] link by email#{' (dry run)' if dry_run}: " \
                      "#{counts.sort.map { |k, v| "#{k.join('/')}=#{v}" }.join(' ').presence || 'nothing'}")
    counts
  end

  # Link-only replicate of +constituent_ids+ (MATCH_MODE); {} without ids.
  def self.match(constituent_ids)
    if constituent_ids.blank?
      Rails.logger.info('[LGL] match: no constituent ids given; nothing to do')
      return {}
    end

    replicate(constituent_ids: constituent_ids, create: false)
  end

  # Counts keyed by outcome (Lgl::Reconciler#apply's symbols). Yields
  # (lgl_id, name, outcome, address id or nil) per junk constituent when a
  # block is given. +constituent_ids+ limits the run to those LGL ids. A dry
  # run writes and enqueues nothing: it reports what the real run would do.
  # +create: false+ links or reviews only; an unmatched constituent counts as
  # :not_created. A real run with +constituent_ids+ remembers the
  # organisations among them in Lgl::KnownOrganisations and replaces
  # Lgl::UnplacedDonors with the ones it left without a customer.
  def self.replicate(constituent_ids: nil, dry_run: false, create: true, &block)
    unless Lgl.enabled?
      Lgl.log_disabled('replicate')
      return {}
    end

    counts = Hash.new(0)
    run = dry_run ? ->(constituent) { replicate_preview(constituent, create) } : replicate_runner(counts, create)
    candidates = replicate_candidates(constituent_ids)
    matching = constituent_ids && !dry_run
    remember_organisations(candidates) if matching
    unplaced = []
    candidates.each do |constituent|
      outcome, address_id = run.call(constituent)
      counts[outcome] += 1
      unplaced << unplaced_entry(constituent, outcome) if Lgl::UnplacedDonors.unplaced?(outcome)
      block&.call(constituent['id'].to_s, Lgl::ConstituentReplicator.full_name(constituent), outcome, address_id)
    end
    Lgl::UnplacedDonors.replace(unplaced) if matching
    Rails.logger.info("[LGL] replicate#{' (dry run)' if dry_run}: " \
                      "#{counts.sort.map { |k, v| "#{k}=#{v}" }.join(' ').presence || 'nothing'}")
    counts
  end

  # Given ids are fetched one GET each (the show response carries emails,
  # streets and phones). Without ids, every constituent is listed in full
  # before anything is written: the search pages by date_updated, and the
  # enqueued writes bump it.
  def self.replicate_candidates(constituent_ids)
    candidates = if constituent_ids
                   find_constituents(constituent_ids)
                 else
                   Lgl.client.search_updated_since(LINK_SCAN_FROM).to_a
                 end
    candidates.uniq { |c| c['id'] }.select { |constituent| Lgl::Reconciler.junk_kind(constituent) }
  end

  def self.find_constituents(constituent_ids)
    constituent_ids.filter_map do |id|
      Lgl.client.find(id).tap do |constituent|
        Rails.logger.info("[LGL] replicate: constituent #{id} not found") if constituent.nil?
      end
    end
  end

  # Remembers the organisations among +constituents+ for the donor import.
  def self.remember_organisations(constituents)
    Lgl::KnownOrganisations.add(constituents.select { |constituent| Lgl.organisation?(constituent) }.pluck('id'))
  end

  def self.unplaced_entry(constituent, outcome)
    { lgl_id: constituent['id'].to_s, name: Lgl::ConstituentReplicator.full_name(constituent),
      outcome: outcome, recorded_at: Time.current }
  end

  # A callable constituent -> [outcome, id of the address it linked, created
  # or re-pointed, or nil]. One reconciler per run. Read-write: its syncs are
  # enqueued STAGGER apart in order. Read-only: only writable addresses get a
  # sync, enqueued at once (they are few); each other one is counted in
  # +counts+ as :sync_skipped_readonly.
  def self.replicate_runner(counts, create)
    enqueued = 0
    address_id = nil
    # Always LINK_TRIGGER, whatever reason the reconciler passes: any other
    # reason lets LglSyncAddressJob create a new LGL constituent when the
    # tagged one 404s, and the backfill must never create in LGL.
    link = LglSyncAddressJob::LINK_TRIGGER
    enqueue = lambda do |address, _reason|
      address_id = address.id
      if !Lgl.read_only?
        Resque.enqueue_in(STAGGER * enqueued, LglSyncAddressJob, address.id, link)
        enqueued += 1
      elsif Lgl.writable?(address.id)
        Resque.enqueue(LglSyncAddressJob, address.id, link)
      else
        counts[:sync_skipped_readonly] += 1
      end
    end
    reconciler = Lgl::Reconciler.new(reason: 'replicate', enqueue: enqueue, create: create)
    lambda do |constituent|
      address_id = nil
      [reconciler.apply(constituent), address_id]
    end
  end

  # What replicate_runner would do, without writing.
  def self.replicate_preview(constituent, create)
    return [:org_skipped, nil] if Lgl.organisation?(constituent)

    tagged = Lgl::Reconciler.tagged_addresses(constituent['id'])
    return [tagged.one? ? :repointed : :review, tagged.first&.id] if tagged.any?

    skip = Lgl::ConstituentReplicator.skip_reason(constituent)
    return [skip, nil] if skip

    match, address = Lgl::ConstituentReplicator.match_by_email(constituent)
    case match
    when :one_match then [:linked, address.id]
    when :several_matches then [:review, nil]
    else [new_address_preview(constituent, create), nil]
    end
  end

  def self.new_address_preview(constituent, create)
    return :not_created unless create

    address = Lgl::ConstituentReplicator.build_address(constituent)
    Lgl::ConstituentReplicator.invalid_email?(address) ? :invalid_email : :created
  end
  private_class_method :replicate_candidates, :find_constituents, :remember_organisations, :unplaced_entry, :replicate_runner, :replicate_preview, :new_address_preview
end
