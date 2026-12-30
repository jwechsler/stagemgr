# Emails the administrator what NoticeLog holds. Runs at 8 AM (schedule.yml).
#
# Daily: the browser policy reports whose source and rule were not in the log
# before the last run; nothing new sends nothing. Mondays: every source of the
# past week, new or not, and the addresses that passed a measured rate limit.
# Files are deleted after RETENTION, so a source not reported for that long
# counts as new when it returns.
class NoticeDigest
  @queue = :notification

  RETENTION = 30.days
  MAX_LINES = 5_000
  MAX_ROWS = 100

  # One blocked source and the rule it broke.
  Source = Struct.new(:name, :rule, :reports, :page, :fresh, keyword_init: true)
  # One address that passed one limit, and in how many periods.
  Limit = Struct.new(:rule, :ip, :limit, :period, :times, :refused, keyword_init: true)

  def self.perform
    new(Time.current.change(usec: 0)).run
  end

  def initialize(now)
    @now = now
    @since = JobMetadata.last_run(self.class.name)
    @weekly = now.monday?
  end

  def run
    deliver if sources.any? || limits.any?
    JobMetadata.record_run_at(self.class.name, @now)
    NoticeLog.delete_before((@now - RETENTION).to_date)
  end

  private

  def deliver
    recipient = Rails.configuration.x.email_address['supervisor_notifications']
    raise 'NoticeDigest needs an email.addresses.supervisor_notifications address in server.yml' if recipient.blank?

    digest = { sources: sources, limits: limits, lines: lines, weekly: @weekly }
    NotificationMailer.notice_digest(recipient, digest).deliver_now
  end

  def reports
    @reports ||= NoticeLog.entries(PolicyReportsController::KIND, from: @now - RETENTION, to: @now)
  end

  # The reports this email is about, by source and rule.
  def reported
    @reported ||= begin
      known = reports.select { |report| report['at'] < @since }.to_set { |report| key(report) }
      start = @weekly ? [@since, @now - 7.days].min : @since
      recent = reports.select { |report| report['at'] >= start }.group_by { |report| key(report) }
      recent.map { |key, group| [key, group, known.exclude?(key)] }
            .select { |_key, _group, fresh| @weekly || fresh }
    end
  end

  def sources
    @sources ||= reported.map do |(name, rule), group, fresh|
      Source.new(name: name, rule: rule, reports: group.size, page: group.first['page'], fresh: fresh)
    end.sort_by { |source| [source.fresh ? 0 : 1, -source.reports] }
  end

  def limit_notices
    @limit_notices ||= if @weekly
                         NoticeLog.entries(RackAttack::LimitNotice::KIND, from: @now - 7.days, to: @now)
                       else
                         []
                       end
  end

  def limits
    @limits ||= limit_notices.group_by { |notice| notice.values_at('rule', 'ip') }.map do |(rule, ip), group|
      Limit.new(rule: rule, ip: ip, limit: group.last['limit'], period: group.last['period'],
                times: group.size, refused: group.any? { |notice| notice['refused'] })
    end.sort_by { |limit| -limit.times }
  end

  # The log lines behind the email, in a file that stays small enough to mail.
  def lines
    entries = reported.flat_map { |_key, group, _fresh| group } + limit_notices
    text = entries.sort_by { |entry| entry['at'] }.first(MAX_LINES)
                  .map { |entry| entry.merge('at' => entry['at'].iso8601).to_json }
    text << "#{entries.size - MAX_LINES} more lines left out" if entries.size > MAX_LINES
    text
  end

  def key(report)
    report.values_at('source', 'rule')
  end
end
