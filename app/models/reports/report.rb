require 'csv'

class Report
  include NotifyOnCompletion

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
    file_store.notes = [notes, (FileStore::OPT_INS_UNREADABLE_NOTICE if @opt_ins_unreadable)].compact.join("\n")
    save_report_as_csv(file_name, file_store)
  end

  def save_report_as_csv(file_path, filestore)
    csv_string = CSV.generate do |csv|
      csv << header_labels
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

  # The CSV header row. The headers themselves are the row keys; a report
  # whose file should read differently overrides this.
  def header_labels
    headers
  end

  # Attaches the data to the FileStore from memory. Only the base name of
  # file_path is used, as the name the file downloads under; nothing is written
  # outside Active Storage.
  def write_file_data(file_path, filestore, data)
    filestore.datafile.attach(io: StringIO.new(data), filename: File.basename(file_path),
                              content_type: 'text/plain')
    filestore.worker = FileStore::REPORT
    filestore.save
    # @todo notify user that report is generated
    filestore
  end

  protected

  # Who has opted in to these productions' email lists, by lower-case email. When
  # MyEmma cannot be read the report goes on without them, and the file it saves
  # carries FileStore::OPT_INS_UNREADABLE_NOTICE.
  def opted_in_members_by_email(productions)
    attendees = EmailListAttendees.for_productions(productions)
    @opt_ins_unreadable = attendees.unavailable?
    attendees.members_by_email
  end

  # The theaters whose External ID tags a row may carry, out of the theaters
  # the row is about. External IDs go into a theater user's file only, and
  # only for theaters that user belongs to; the file of box office staff, of
  # an administrator, or of a report with no reporting user carries none.
  def external_id_theater_ids(row_theater_ids)
    reporting_theater_user_theater_ids & Array(row_theater_ids).map(&:to_i)
  end

  def reporting_theater_user_theater_ids
    @reporting_theater_user_theater_ids ||= reporting_user&.is_theater_user? ? reporting_user.theater_ids : []
  end

  # Whether the file is for box office staff or an administrator.
  def reported_by_staff?
    reporting_user.present? && !reporting_user.is_theater_user?
  end

  def reporting_user
    return @reporting_user if defined?(@reporting_user)

    @reporting_user = User.find_by(id: reporting_user_id)
  end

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
end
