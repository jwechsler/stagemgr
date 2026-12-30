require 'rails_helper'

RSpec.describe Report, type: :model do
  describe '#report_filename' do
    subject(:report) { Report.new([], nil) }

    def filename_for(name)
      report.send(:report_filename, name)
    end

    it 'writes a bare filename to the system tmpdir' do
      path = filename_for('broadcast-log-1.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('broadcast-log-1.csv')
    end

    it 'parameterizes spaces and punctuation in the filename' do
      path = filename_for('Weekly Box Office (Final).csv')
      expect(File.basename(path)).to eq('weekly-box-office-final.csv')
    end

    # Regression: a production name containing "/" used to make File.dirname
    # report a phantom directory ("Los Regalos"), bypassing the tmpdir fallback
    # and raising Errno::ENOENT when File.new tried to open it for writing.
    it 'does not treat a slash in the name as a directory' do
      path = filename_for('Los Regalos/The Gifts (Peru)-attendees-1.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('los-regalos-the-gifts-peru-attendees-1.csv')
      expect(Dir.exist?(File.dirname(path))).to be(true)
    end

    it 'produces a writable path for a slashed name' do
      path = filename_for('A/B/C-report.csv')
      expect { File.write(path, 'ok') }.not_to raise_error
      File.delete(path) if File.exist?(path)
    end

    it 'falls back to tmpdir when the supplied directory does not exist' do
      path = filename_for('/nonexistent/path/report.csv')
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('nonexistent-path-report.csv')
      expect { File.write(path, 'ok') }.not_to raise_error
      File.delete(path) if File.exist?(path)
    end

    it 'honors an explicitly supplied directory that exists' do
      path = filename_for(File.join(Dir.tmpdir, 'audience-cohort.csv'))
      expect(File.dirname(path)).to eq(Dir.tmpdir)
      expect(File.basename(path)).to eq('audience-cohort.csv')
    end

    it 'defaults the extension to .csv when none is given' do
      path = filename_for('some-report')
      expect(File.extname(path)).to eq('.csv')
    end
  end

  describe 'saving a report file' do
    let(:user) { FactoryBot.create(:user) }

    def files_on_disk
      [Dir.tmpdir, Rails.root.to_s, Dir.pwd].uniq.index_with { |dir| Dir.glob('*.csv', base: dir).sort }
    end

    def expect_no_new_files
      before = files_on_disk
      result = yield
      expect(files_on_disk).to eq(before)
      result
    end

    it 'stores the file under its base name and leaves nothing on disk' do
      report = Report.new(%i[name note], user.id)
      report.data = [{ name: 'Zoë', note: 'a, b' }]

      file_store = expect_no_new_files do
        report.save_report_to_filestore('/tmp/attendees_270104_270105.csv', 'Attendees')
      end

      file_store.reload
      expect(file_store).to have_attributes(user_id: user.id, worker: FileStore::REPORT, notes: 'Attendees')
      expect(file_store.datafile.filename.to_s).to eq('attendees_270104_270105.csv')
      expect(file_store.datafile.content_type).to eq('text/csv')
      expect(file_store.datafile.download.force_encoding('UTF-8')).to eq("name,note\nZoë,\"a, b\"\n")
    end

    it 'stores a simple report the same way' do
      report = SimpleReport.new(%w[a b], user.id)
      report.data << [1, 2]

      file_store = expect_no_new_files { report.save_report_to_filestore('/tmp/simple.csv') }

      expect(file_store.reload.datafile.download).to eq("a,b\n1,2\n")
    end

    # This report names its file without a folder, which used to put it in the
    # folder the worker runs from.
    it 'leaves nothing in the working folder for a report with a bare file name' do
      report = FlexPassUsageReport.new(Date.new(2027, 1, 4), Date.new(2027, 1, 5), nil, user.id)

      file_store = expect_no_new_files { report.create }

      expect(file_store.reload.datafile.filename.to_s).to eq('flex_pass_usage__270104_270105.csv')
    end

    it 'leaves nothing on disk when storing the file fails' do
      report = SimpleReport.new(%w[a], user.id)
      allow_any_instance_of(FileStore).to receive(:save).and_raise(StandardError, 'storage full')

      expect_no_new_files do
        expect { report.save_report_to_filestore('/tmp/failed.csv') }.to raise_error('storage full')
      end
    end
  end
end
