# Records for the report email to administrators (one JSON object a line), kept
# apart from the application log so they can be read back by day:
# log/notices/<kind>-<date>.log.
class NoticeLog
  class << self
    # Never raises: a full disk must not fail the request that is being noted.
    def write(kind, fields)
      now = Time.current
      FileUtils.mkdir_p(directory)
      File.open(path_for(kind, now.to_date), 'a') do |file|
        file.write("#{{ at: now.iso8601 }.merge(fields).to_json}\n")
      end
    rescue StandardError => e
      Rails.logger.warn("[notice-log] could not write #{kind}: #{e.class}: #{e.message}")
    end

    def path_for(kind, date)
      directory.join("#{kind}-#{date.iso8601}.log")
    end

    def directory
      Rails.root.join('log/notices')
    end
  end
end
