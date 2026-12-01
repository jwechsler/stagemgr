require 'csv'

class Report
  include NotifyOnCompletion

  ONLY_FULL_GROUP_BY_FLAG = 'ONLY_FULL_GROUP_BY'.freeze

  attr_accessor :headers, :data
  attr_reader :reporting_user_id

  def initialize(headers, reporting_user_id = nil)
    @headers = headers
    @data = {}
    @reporting_user_id = reporting_user_id
  end

  def self.tidy_output(f)
    Admin::ReportsHelper.tidy_output(f)
  end

  def save_report_to_filestore(file_name, notes = 'Report')
    # now, output the various production reports
    # @todo refactor for new delf.data format.
    file_store = FileStore.new
    file_store.worker = FileStore::REPORT
    file_store.user_id = reporting_user_id
    file_store.notes = notes
    save_report_as_csv(file_name, file_store)
  end

  def save_report_as_csv(file_path, filestore = nil)
    csv_string = CSV.generate do |csv|
      csv << headers
      if data.is_a? Hash
        # if simple array, then dump array into csv
        data.each do |key, rows|
          rows.each do |row|
            next if row.nil?

            csv << headers.map do |h|
              h == :Segment ? key : Report.tidy_output(row[h])
            end
          end
        end else
              data.each do |row|
                csv << headers.map { |h| Report.tidy_output(row[h]) }
              end
      end
    end
    write_file_data(file_path, filestore, csv_string)
  end

  def write_file_data(file_path, filestore, data)
    f = File.new(file_path, 'w')
    f.puts(data)
    f.close
    if filestore.nil?
      file_path
    else
      filestore.datafile.attach(io: File.open(file_path), filename: File.basename(file_path),
                                content_type: 'text/plain')
      filestore.worker = FileStore::REPORT
      filestore.save
      File.delete(file_path)
      # @todo notify user that report is generated
      filestore
    end
  end

  protected

  def report_filename(filename)
    dir_name = File.dirname(filename)
    extension = File.extname(filename)
    extension = '.csv' if extension.blank?

    # Only honor an explicitly supplied directory that actually exists. A bare
    # filename built from user data (e.g. a production name containing "/")
    # makes File.dirname report a phantom directory, which previously slipped
    # past the "." / empty check and caused File.new to raise Errno::ENOENT.
    # In that case the leading path fragment is really part of the name, so we
    # sanitize the whole filename and write to the system tmpdir.
    if dir_name != '.' && !dir_name.empty? && Dir.exist?(dir_name)
      base_filename = File.basename(filename, File.extname(filename))
      sanitized_filename = "#{base_filename.parameterize}#{extension}"
    else
      dir_name = Dir.tmpdir
      name_without_extension = filename.delete_suffix(File.extname(filename))
      sanitized_filename = "#{name_without_extension.parameterize}#{extension}"
    end

    full_path = File.join(dir_name, sanitized_filename)

    full_path.to_s
  end

  def report_data(file_name = nil)
    return [headers, data] if reporting_user_id.nil?

    save_report_to_filestore(file_name)
  end

  # Runs the block with ONLY_FULL_GROUP_BY removed from this session's
  # sql_mode, for legacy report queries that group by a derived month but
  # order by the raw column, which MySQL rejects under that flag. An ensure
  # puts back the exact original sql_mode however the block exits, so a
  # relaxed connection never returns to the pool. with_connection yields the
  # connection already leased to this thread, or leases one until the block
  # ends, so every model query in the block runs on it. Materialise every
  # result (sum, count, pluck, to_h) inside the block: a lazy relation that
  # escapes would run strict after the restore.
  def without_only_full_group_by
    ActiveRecord::Base.with_connection do |conn|
      original = conn.select_value('SELECT @@SESSION.sql_mode')
      conn.execute("SET SESSION sql_mode = #{conn.quote(relaxed_sql_mode(original))}")
      block_error = nil
      begin
        yield
      rescue Exception => e # rubocop:disable Lint/RescueException -- recorded and re-raised unchanged
        block_error = e
        raise
      ensure
        restore_sql_mode(conn, original, block_error)
      end
    end
  end

  private

  def relaxed_sql_mode(sql_mode)
    sql_mode.split(',').reject { |flag| flag.casecmp?(ONLY_FULL_GROUP_BY_FLAG) }.join(',')
  end

  # If the restore fails the session may still be relaxed, so the connection
  # is discarded rather than checked back in. An exception from the block
  # keeps propagating (the restore failure is logged); otherwise the restore
  # failure is raised.
  def restore_sql_mode(conn, original, block_error)
    conn.execute("SET SESSION sql_mode = #{conn.quote(original)}")
  rescue StandardError => e
    conn.throw_away!
    raise unless block_error

    Rails.logger.error("Report: could not restore sql_mode, connection discarded: #{e.class}: #{e.message}")
  end
end
