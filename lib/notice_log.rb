# Records for the report email to administrators (one JSON object a line), kept
# apart from the application log so they can be read back by day:
# log/notices/<kind>-<date>.log.
class NoticeLog
  # A day's file stops growing here; later notices of that day are dropped.
  MAX_BYTES = 10.megabytes

  class << self
    # Never raises: a full disk must not fail the request that is being noted.
    def write(kind, fields)
      now = Time.current
      path = path_for(kind, now.to_date)
      return if File.size?(path).to_i >= MAX_BYTES

      FileUtils.mkdir_p(directory)
      File.open(path, 'a') do |file|
        file.write("#{{ at: now.iso8601 }.merge(fields).to_json}\n")
      end
    rescue StandardError => e
      Rails.logger.warn("[notice-log] could not write #{kind}: #{e.class}: #{e.message}")
    end

    # The notices of one kind written from `from` until just before `to`, each a
    # Hash with its Time under 'at'. Lines that cannot be read are skipped.
    def entries(kind, from:, to:)
      files(kind).select { |_path, date| date.between?(from.to_date, to.to_date) }
                 .flat_map { |path, _date| path.readlines.filter_map { |line| parse(line) } }
                 .select { |entry| entry['at'] >= from && entry['at'] < to }
    end

    # Deletes the files of every kind for days before `date`.
    def delete_before(date)
      files('*').each { |path, day| path.delete if day < date }
    end

    def path_for(kind, date)
      directory.join("#{kind}-#{date.iso8601}.log")
    end

    def directory
      Rails.root.join('log/notices')
    end

    private

    # [path, date] of each file of the kind, oldest first.
    def files(kind)
      directory.glob("#{kind}-*.log").filter_map do |path|
        date = path.basename.to_s[/\d{4}-\d{2}-\d{2}(?=\.log\z)/]
        [path, Date.iso8601(date)] if date
      end.sort_by(&:last)
    end

    def parse(line)
      entry = JSON.parse(line)
      entry.merge('at' => Time.zone.iso8601(entry['at']))
    rescue JSON::ParserError, ArgumentError, TypeError, NoMethodError
      nil
    end
  end
end
