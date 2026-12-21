# frozen_string_literal: true

require 'resque-lock-timeout'
require 'resque-retry'

# Links one Stagemgr address to its Little Green Light constituent. Name,
# street and phone are pushed to an existing constituent only when the trigger
# is EDIT_TRIGGER (the address was edited in Stagemgr); every other trigger
# (donation, manual, poll, sweep) only makes the constituent's external id
# equal this address's id, so LGL staff corrections are never overwritten by
# an older Stagemgr copy. A new constituent always gets the full payload.
#
# On MANUAL_TRIGGER (Re-sync) a tagged address first pulls newer name, street
# and phone from LGL (Lgl::ContactPull), so a Re-sync after an LGL-side edit
# updates Stagemgr instead of overwriting LGL. The pull reads the constituent
# as fetched, before any re-point: it happens only when LGL's external id
# already equals this address's id. EDIT_TRIGGER never pulls (Stagemgr is the
# newer side by definition).
#
# On an edit, street and phone go through LGL's per-entry endpoints: only the
# constituent's preferred entry is edited in place (or a preferred Home entry
# added when it has none), so its other entries are never touched. Before the
# first write the job logs which constituent fields and groups it is about to
# change and how (the preferred street or phone entry's LGL id when edited in
# place, or "add"). Values are never logged: patron names, streets and phones
# do not belong in the info log, so it is a record of what changed, not an
# undo trail.
#
# The ONLY code that writes an address's LGL link. Idempotent: everything is
# read at run time, so duplicate or stale enqueues are harmless.
#
#   1. Tagged with an LGL ID: find it. Gone (404) -> a dead link: keep the tag
#      for now and carry on as untagged. An adopt replaces it; a merge drops
#      it first, so the keeper is never flagged for the dead id as a second
#      LGL ID. Otherwise point its external id at
#      this address (and push contact fields on EDIT_TRIGGER). A "matches
#      several customers" review naming this constituent is cleared: the tag
#      already answers which customer it is. An "Also LGL constituent N"
#      review is cleared when N is gone (404): staff merged the two in LGL and
#      it kept this one. That costs one more find, only when such a review
#      exists.
#      A tagged constituent that is an organisation (Lgl.organisation?) is
#      skipped with a log line: no LGL write, no pull, no review change, no
#      gift history refresh, and the tag stays for a person to look at.
#   2. A constituent already carrying this address's id -> adopt it (never an
#      organisation: those are ignored here).
#   3. Email -> Lgl::ConstituentResolver decides adopt / review / merge / create
#      (organisations are never candidates).
#      Merge: the email is on a constituent linked to a same-name twin, so LGL
#      says the two are one person; Lgl::AddressMerger merges them (lowest id
#      kept) and a fresh run for the keeper re-points LGL (queued by
#      Address#merge_and_purge when the keeper has an LGL ID, else here).
#      Nothing is written to LGL in this run.
#   4. Create a new constituent. A dead link is never re-created
#      automatically: unless the trigger is MANUAL_TRIGGER (staff clicked Link
#      to LGL / Re-sync), the dead tag stays and the address gets an LGL Review
#      tag instead. A never-linked address may be created by any trigger
#      except LINK_TRIGGER, which only adopts and otherwise logs and skips.
#
# Echo guard: every LGL write bumps the constituent's updated_at, which would
# make a later poll see LGL as the newer side and pull its (older) name, street
# and phone over Stagemgr's. So after any write that actually happened (not
# skipped read-only) the address is touched, putting its updated_at after
# LGL's bump; Lgl::ContactPull allows for clock skew between the two. touch
# changes no LGL_SYNCED_COLUMNS, so it queues no edit push.
#
# Gift history: a fresh link (adopt or create) and a Re-sync (MANUAL_TRIGGER)
# of a tagged address refresh the address's LGL Lapsed tag through
# Lgl::GiftHistoryRefresh, one more read of LGL. No other tagged run does
# (LINK_TRIGGER from the replicate run, poll, sweep, edit): LglGiftHistoryWalk
# covers every linked customer weekly. A gift history error is logged and never
# fails the sync.
#
# A fresh link (adopt or create) also queues LglReplicateDonationJob for each
# of the address's processed default-theater donations since
# LglSetting.gifts_since that has no LGL gift yet: the hands-free recovery for
# a donation skipped while its address awaited LGL review, or whose replicate
# job gave up.
#
# LGL errors raise (resque-retry retries a few times, then the failed queue).
# In read-only environments Lgl::Client skips writes and returns nil.
#
# Deliberately NOT a @loner. resque-lock-timeout's loner check runs at enqueue
# time and reads Redis; resque-scheduler moves delayed jobs (Resque.enqueue_in,
# resque-retry's @retry_delay) onto the queue inside a Redis MULTI, where that
# read returns a Redis::Future and the check raises, so the job is silently
# dropped. The perform-time lock (@lock_timeout, keyed per address) still
# keeps two runs for one address from overlapping; a burst of edits may queue
# several runs, and the later ones find nothing left to push.
class LglSyncAddressJob
  extend Resque::Plugins::LockTimeout
  extend Resque::Plugins::Retry

  @queue = :maintenance

  @lock_timeout = 300 # perform-time lock only: see the class comment on @loner

  @retry_limit = 3
  @retry_delay = 60

  # Trigger reason for an address edit: the only one that pushes contact fields.
  EDIT_TRIGGER = 'change'

  # Trigger reason for the Link to LGL / Re-sync button: the only one that may
  # replace a dead link with a new constituent.
  MANUAL_TRIGGER = 'manual'

  # Trigger reason for LglBackfillLinks.link_by_email and for addresses that
  # Lgl::ConstituentReplicator linked or created: adopts a tagged or
  # email-matched constituent; never creates.
  LINK_TRIGGER = 'link'

  # Trigger reason after two Stagemgr addresses were merged: re-points LGL at
  # the keeper; never pushes contact fields.
  MERGE_TRIGGER = 'merge'

  Outcome = Struct.new(:action, :constituent_id, :reason)

  # One lock per address whatever triggered it: the reason is only for the log.
  def self.redis_lock_key(address_id, *_reason)
    ['lock', name, address_id.to_i].join(':')
  end

  def self.perform(address_id, reason = MANUAL_TRIGGER)
    return Lgl.log_disabled("sync of address ##{address_id}") unless Lgl.enabled?

    address = Address.find_by(id: address_id)
    return if address.nil? || address.placeholder?

    manual = reason == MANUAL_TRIGGER
    outcome = new(address, Lgl.client, push_contact: reason == EDIT_TRIGGER,
                                       may_replace_dead_link: manual, pull_contact: manual,
                                       may_create: reason != LINK_TRIGGER).sync
    Rails.logger.info("[LGL] address ##{address.id}: #{outcome.action} constituent " \
                      "#{outcome.constituent_id || '-'} (#{outcome.reason}; trigger: #{reason})")
    outcome
  end

  def initialize(address, client, push_contact: false, may_replace_dead_link: false, pull_contact: false,
                 may_create: true)
    @address = address
    @may_create = may_create
    @pull_contact = pull_contact
    @client = client
    @push_contact = push_contact
    @may_replace_dead_link = may_replace_dead_link
    @dead_lgl_id = nil
    @wrote_to_lgl = false
  end

  # ensure: a write that succeeded before a later request raised still bumped
  # LGL's updated_at.
  def sync
    sync_tagged || sync_by_external_id || sync_by_email || create
  ensure
    @address.touch if @wrote_to_lgl
  end

  private

  def sync_tagged
    lgl_id = @address.lgl_id
    return nil if lgl_id.blank?

    constituent = @client.find(lgl_id)
    if constituent.nil?
      @dead_lgl_id = lgl_id
      return nil
    end
    return organisation_skipped(constituent) if Lgl.organisation?(constituent)

    # Before pushed?: ContactPull checks LGL's external id as fetched, so a
    # constituent re-pointed by this run is never pulled from.
    pulled = @pull_contact ? Lgl::ContactPull.new(@address, constituent).apply! : []
    action = pushed?(constituent) ? :updated : :unchanged
    clear_resolved_review(constituent)
    clear_merged_review(constituent)
    refresh_gift_history if @pull_contact
    Outcome.new(action, constituent['id'], pulled.any? ? "tagged; pulled #{pulled.join(', ')}" : 'tagged')
  end

  # Organisations are never synced (Lgl.organisation?). The address keeps its
  # tag: a person decides whether the link was wrong.
  def organisation_skipped(constituent)
    reason = 'tagged constituent is an organisation; not synced'
    Rails.logger.info("[LGL] address ##{@address.id}: constituent #{constituent['id']} is an organisation; not synced")
    Outcome.new(:skipped, constituent['id'], reason)
  end

  # The several-matches review asks "which of these customers is constituent
  # N?"; an address tagged with N answers it. It can still carry that review
  # when staff linked one candidate (Re-sync clears it) and then merged another
  # candidate into it: Address#update_from copies the newer record's tags,
  # review included. Only the review naming this constituent is cleared; any
  # other reason still needs a person.
  def clear_resolved_review(constituent)
    resolved = Lgl::ConstituentReplicator.several_matches_prefix(constituent['id'])
    @address.clear_lgl_review! if @address.lgl_review_reason.to_s.include?(resolved)
  end

  # "Also LGL constituent N" asks staff to merge N with the tagged constituent
  # in LGL. Once N is a confirmed 404 and the tagged one still exists, LGL kept
  # the one tagged here, so nothing is left to do.
  def clear_merged_review(constituent)
    other_id = @address.lgl_review_other_constituent_id
    return if other_id.nil? || other_id == constituent['id'].to_s

    @address.clear_lgl_review! if @client.find(other_id).nil?
  end

  def sync_by_external_id
    found = @client.search_by_external_id(@address.id).reject { |constituent| Lgl.organisation?(constituent) }
    return nil if found.empty?
    return adopt(found.first, 'external id matches') if found.one?

    ids = Lgl::ReviewList.constituent_id_list(found.pluck('id'))
    review("LGL constituents #{ids} carry external id #{@address.id}")
  end

  def sync_by_email
    return nil if @address.email.blank?

    candidates = @client.search_by_email(@address.email)
    decision = Lgl::ConstituentResolver.decide(@address, candidates,
                                               address_lookup: ->(id) { Address.find_by(id: id, placeholder: false) })
    case decision.action
    when :adopt then adopt(decision.constituent, decision.reason)
    when :review then review(decision.reason)
    when :merge then merge(decision)
    end
  end

  def merge(decision)
    other = decision.other_address
    result, keeper = merge_without_dead_link(other)
    case result
    when :merged
      # merge_and_purge queued the merge sync if the keeper has an LGL ID. The
      # twin may be linked by external id alone, untagged: run the keeper
      # now so it adopts that constituent.
      Resque.enqueue(self.class, keeper.id, MERGE_TRIGGER) if keeper.lgl_id.blank?
      Outcome.new(:merged, decision.constituent['id'], decision.reason)
    when :in_flight
      review("Same person as ##{other.id} in LGL; merge skipped while an order is in progress")
    when :not_writable
      review("Same person as ##{other.id} in LGL; merge skipped because LGL is read-only for these addresses")
    else
      review("Same person as ##{other.id} in LGL but not a Stagemgr duplicate; merge skipped")
    end
  end

  # A dead LGL ID left on the address would survive Address#merge_and_purge as
  # a conflicting second LGL ID, and the keeper would be flagged "Also LGL
  # constituent <dead id>: merge the two in LGL" for a constituent LGL has
  # already merged away. Drop it first; put it back if the merge is skipped,
  # so the address still shows as a dead link.
  def merge_without_dead_link(other)
    return Lgl::AddressMerger.merge_pair(@address, other) unless @dead_lgl_id

    result = nil
    begin
      @address.clear_lgl_id!
      result, keeper = Lgl::AddressMerger.merge_pair(@address, other)
      [result, keeper]
    ensure
      @address.set_lgl_id!(@dead_lgl_id) unless result == :merged
    end
  end

  # Adopting writes the local tag even when the PATCH was skipped read-only:
  # the constituent's id is already known. link replaces a dead tag.
  def adopt(constituent, why)
    pushed?(constituent)
    link(constituent['id'])
    Outcome.new(:adopted, constituent['id'], why)
  end

  def create
    return link_skipped unless @may_create
    return dead_link_review if @dead_lgl_id && !@may_replace_dead_link

    # A dead tag is replaced by link below, so a read-only skip keeps it.
    created = written(@client.create(Lgl::ConstituentPayload.for_create(@address), for_address_id: @address.id))
    # Skipped by the read-only guard: there is no id to tag.
    return Outcome.new(:create_skipped, nil, 'read-only') if created.nil?

    link(created['id'])
    Outcome.new(:created, created['id'], 'no existing constituent')
  end

  # LINK_TRIGGER: no LGL write, no review tag, no touch.
  def link_skipped
    reason = 'link found no matching constituent; nothing created'
    Rails.logger.info("[LGL] address ##{@address.id}: #{reason}")
    Outcome.new(:skipped, nil, reason)
  end

  def dead_link_review
    review("LGL constituent #{@dead_lgl_id} no longer exists and no LGL constituent matches; " \
           'use Re-sync with LGL to create a new one')
  end

  def review(reason)
    @address.lgl_review!(reason)
    Outcome.new(:review, nil, reason)
  end

  # Pushes any differences; true when anything was sent (or skipped read-only),
  # false when LGL already matches.
  def pushed?(constituent)
    payload = Lgl::ConstituentPayload.for_update(@address, constituent, push_contact: @push_contact)
    changes = @push_contact ? Lgl::ContactChanges.new(@address, constituent) : nil
    street = changes&.street
    phone = changes&.phone
    return false unless payload || street || phone

    log_before_edit(constituent, payload, street, phone) if changes
    written(@client.update(constituent['id'], payload, for_address_id: @address.id)) if payload
    apply_street(constituent['id'], street) if street
    apply_phone(constituent['id'], phone) if phone
    true
  end

  # Group names and LGL entry ids only, never values (see class comment).
  def log_before_edit(constituent, payload, street, phone)
    parts = []
    parts << "fields #{payload.keys.join(', ')}" if payload
    { street: street, phone: phone }.each do |group, operation|
      parts << "#{group} (#{edit_target(operation)})" if operation
    end
    Rails.logger.info("[LGL] address ##{@address.id}: before edit, constituent #{constituent['id']} " \
                      "changing #{parts.join('; ')}")
  end

  def edit_target(operation)
    operation.action == :update ? "preferred entry #{operation.id}" : 'add preferred entry'
  end

  def apply_street(constituent_id, operation)
    written(
      if operation.action == :update
        @client.update_street_address(operation.id, operation.attrs, for_address_id: @address.id)
      else
        @client.add_street_address(constituent_id, operation.attrs, for_address_id: @address.id)
      end
    )
  end

  def apply_phone(constituent_id, operation)
    written(
      if operation.action == :update
        @client.update_phone_number(operation.id, operation.attrs, for_address_id: @address.id)
      else
        @client.add_phone_number(constituent_id, operation.attrs, for_address_id: @address.id)
      end
    )
  end

  # Notes a write that reached LGL (the client returns nil when it skipped one
  # read-only) for the echo guard; returns the response unchanged.
  def written(response)
    @wrote_to_lgl = true unless response.nil?
    response
  end

  def link(constituent_id)
    @address.set_lgl_id!(constituent_id)
    @address.clear_lgl_review!
    refresh_gift_history
    enqueue_gift_replication
  end

  # The hands-free recovery for a donation that was skipped while its address
  # awaited LGL review, or whose replicate job gave up. Nothing before go-live.
  def enqueue_gift_replication
    since = LglSetting.gifts_since
    return if since.nil?

    DonationOrder.where(address_id: @address.id, theater_id: Theater.default_theater&.id, lgl_gift_id: nil,
                        status: [Order::PROCESSED, Order::FULFILLED])
                 .where(created_at: since..)
                 .pluck(:id)
                 .each { |order_id| Resque.enqueue(LglReplicateDonationJob, order_id) }
  end

  # The link is already written: a gift history failure is left for the
  # weekly walk rather than retrying (and re-running) the whole sync.
  def refresh_gift_history
    Lgl::GiftHistoryRefresh.refresh(@address, client: @client)
  rescue Lgl::Error => e
    Rails.logger.error("[LGL] address ##{@address.id}: gift history refresh failed: #{e.class}: #{e.message}")
    nil
  end
end
